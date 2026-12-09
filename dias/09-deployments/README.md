# Día 9: Deployments, rolling updates y rollback

Hoy vas a desplegar la app del Adviento con un Deployment. Después la vamos a actualizar sin cortar el servicio y, cuando una versión salga mal, vamos a volver atrás.

## El concepto

Ayer vimos que un Pod suelto no vuelve si se borra y que casi no se puede cambiar. Por eso, en la práctica nadie crea Pods a mano. Lo que se crea es un Deployment, y él se encarga de los Pods.

- Un **Deployment** describe tu app, es decir, qué imagen usa, cuántas copias (réplicas) quieres y cómo se actualiza. Adentro trae un **template**, que es el molde de los Pods que va a crear.
- El Deployment no maneja los Pods directamente, sino que crea un **ReplicaSet**. El único trabajo del ReplicaSet es mantener la cantidad de Pods que pediste, así que si borras uno, crea otro de inmediato.
- Para saber qué Pods le pertenecen, el ReplicaSet usa un **selector** de labels, por ejemplo todos los Pods con `app=adviento`. Los labels que conocimos el día 7 son los que conectan todo.
- Cuando cambias el template (la imagen, una variable de entorno o cualquier cosa dentro de `spec.template`), se crea un ReplicaSet nuevo. El Deployment va subiendo Pods del nuevo y bajando los del viejo de a poco, así la app nunca deja de responder. A esto se le llama **rolling update**.
- Hay dos números que controlan ese cambio. `maxSurge` indica cuántos Pods de más puede haber durante el cambio, y `maxUnavailable` cuántos pueden faltar. Los dos parten en 25%.
- Los ReplicaSets viejos no se borran, sino que quedan con 0 réplicas. Ese es el historial que usa `rollout undo` para volver a una versión anterior.

## Manos a la obra

Hoy vamos a usar tu imagen del día 5, `TU_USUARIO/adviento-app:v1`. El cluster la descarga desde Docker Hub, así que tiene que estar publicada.

> [!TIP]
> Si no hiciste el día 5, o si en `k get pods` ves `ErrImagePull` y en la salida de `k describe pod` aparece `no match for platform`, usa la imagen de respaldo `ghcr.io/codeanding/adviento-app:v1` en lugar de `TU_USUARIO/adviento-app`. Ese error aparece cuando subiste la imagen desde un Mac con Apple Silicon y ahora trabajas en Codespaces o Killercoda, o al revés.

**1. Crea el Deployment**

```bash
k create deployment adviento --image=TU_USUARIO/adviento-app:v1 --replicas=4 --port=8080 --dry-run=client -o yaml > deploy.yaml
k apply -f deploy.yaml
k get deploy,rs,pods -l app=adviento
k get deploy adviento -o jsonpath='{.spec.strategy}'
```

- `k create deployment adviento` arma un Deployment llamado `adviento`. `--replicas=4` pide 4 Pods y `--port=8080` declara el puerto de la app. El contenedor toma el nombre de la imagen sin el usuario ni el tag, o sea `adviento-app`, y lo vamos a necesitar en el paso 3.
- Igual que el día 8, `--dry-run=client -o yaml > deploy.yaml` escribe el YAML sin crear nada, y `k apply -f` lo crea. Si abres el archivo vas a ver `replicas`, el `selector` con `app: adviento` y el `template` con los mismos labels.
- `k get deploy,rs,pods -l app=adviento` muestra los tres niveles de una vez (el Deployment, su ReplicaSet y los 4 Pods), y `-l` filtra por label. Fíjate que el nombre de cada Pod empieza con el nombre del ReplicaSet.
- `-o jsonpath='{.spec.strategy}'` muestra un solo campo del objeto en vez de todo el YAML. En este caso es la estrategia, `RollingUpdate`, con `maxSurge` y `maxUnavailable` en 25%.

Con 4 réplicas, ese 25% equivale a 1 Pod. Durante un cambio puede haber hasta 5 Pods y nunca menos de 3 listos.

**2. Actualiza la app**

La app muestra el valor de la variable `APP_VERSION`, que es parte del template. Vamos a cambiarla:

```bash
k set env deploy/adviento APP_VERSION=v2
k annotate deploy adviento kubernetes.io/change-cause="APP_VERSION=v2"
k rollout status deploy/adviento
k get rs -l app=adviento
```

- `k set env` cambia una variable de entorno del template, y como el template cambió, empieza un rolling update.
- `k annotate` agrega una anotación, que es una nota de texto en el objeto. Aquí la usamos para dejar escrito por qué hiciste el cambio, y Kubernetes la muestra después en el historial.
- `k rollout status` se queda esperando hasta que el cambio termine y va mostrando cuántos Pods nuevos están listos.

En la salida de `k get rs` vas a ver dos ReplicaSets, el nuevo con 4 réplicas y el viejo con 0. Ahora prueba la app:

```bash
k port-forward deploy/adviento 8080:8080
curl localhost:8080      # en otra terminal: ... (v2) en adviento-xxxx
```

`port-forward deploy/adviento` abre el mismo túnel del día 8, esta vez hacia uno de los Pods del Deployment. En la salida de `curl` vas a ver la versión y el nombre del Pod que respondió. Cuando termines, cierra el túnel con Ctrl+C.

> [!NOTE]
> Quizás viste `--record` en tutoriales antiguos, pero ya no existe. Hoy el motivo del cambio se guarda en la anotación `kubernetes.io/change-cause`.

**3. Actualiza sin perder ningún Pod**

```bash
k patch deploy adviento -p '{"spec":{"strategy":{"rollingUpdate":{"maxSurge":1,"maxUnavailable":0}}}}'
```

`k patch` cambia solo los campos que le envías, sin tocar el resto del objeto. El JSON sigue la misma estructura del YAML, así que estos campos quedan en `spec.strategy.rollingUpdate`. Con `maxUnavailable: 0`, el Deployment no puede bajar ningún Pod viejo hasta que uno nuevo esté listo.

Ahora vamos a romper la app a propósito con una imagen que no existe:

```bash
k set image deploy/adviento adviento-app=TU_USUARIO/adviento-app:v99
k annotate deploy adviento kubernetes.io/change-cause="imagen v99" --overwrite
k rollout status deploy/adviento --timeout=30s
k get pods -l app=adviento
```

- `k set image deploy/adviento adviento-app=...` cambia la imagen del contenedor `adviento-app` por la versión `v99`, que no existe en Docker Hub.
- `--overwrite` reemplaza la anotación anterior, porque ya había una.
- `--timeout=30s` hace que `rollout status` deje de esperar a los 30 segundos. Como el cambio no avanza, va a terminar con `error: timed out waiting for the condition`.

Vas a ver un Pod nuevo en `ErrImagePull` o `ImagePullBackOff` (los dos estados se van alternando). Esto pasa porque el nodo intenta descargar la imagen, falla y vuelve a intentarlo cada vez con más tiempo de espera. Mientras tanto, los 4 Pods viejos siguen corriendo, porque con `maxUnavailable: 0` el Deployment no baja ninguno hasta que el nuevo esté listo. Así que la app nunca dejó de responder.

**4. Vuelve atrás**

```bash
k rollout history deploy/adviento
k rollout undo deploy/adviento
k rollout status deploy/adviento
```

- `k rollout history` lista las revisiones, una por cada versión del template, junto con la anotación `change-cause` de cada una.
- `k rollout undo` vuelve a la revisión anterior, la que tenía `APP_VERSION=v2`. Por dentro, vuelve a escalar el ReplicaSet viejo y baja el que estaba roto.

Si quieres ir a una revisión específica, usa `k rollout undo deploy/adviento --to-revision=N`.

Es posible que el `undo` muestre un `Warning` sobre `last-applied-configuration`. Aparece porque creaste el Deployment con `k apply` y después lo cambiaste con otros comandos, pero no afecta el ejercicio de hoy.

**Verifica:**

```bash
codeanding verify 9
```

## Reto extra: blue/green con el selector del Service

Durante un rolling update conviven las dos versiones por unos segundos. A veces eso no es lo que quieres, y prefieres pasar todo el tráfico de una vez y poder volver atrás igual de rápido. Para eso existe blue/green.

1. Crea dos Deployments, `adviento-blue` y `adviento-green`, de 2 réplicas cada uno, con tu imagen y `APP_VERSION` en `blue` y `green`.
2. Crea un Service `adviento-bg` (del puerto 80 al 8080) que envíe el tráfico solo a blue.
3. Deja un Pod `cliente` consultando el Service en un bucle.
4. Pasa todo el tráfico a green cambiando solo el Service, sin tocar los Deployments. Después del cambio, en los logs de `cliente` no tiene que haber errores ni respuestas mezcladas.

Antes de empezar, un concepto que vas a necesitar. Un **Service** es una dirección fija que reparte el tráfico entre todos los Pods que coinciden con su selector de labels (lo vemos en detalle mañana). Si cambias el selector, el tráfico pasa a otros Pods al instante.

Pistas:
- Los dos Deployments comparten un label (`app`) y se distinguen por otro (`color`).
- `k expose deploy` copia el selector del Deployment, así que revisa qué selector quedó.
- `k patch svc` con un merge patch cambia solo las claves que le envías.
- Puedes ver a qué Pods apunta el Service con `k get endpointslices -l kubernetes.io/service-name=adviento-bg`.
- Para el cliente puedes usar `busybox:1.38` con `wget -qO- -T 1 http://adviento-bg` dentro de un `while`.

```bash
codeanding verify 9 --extra
```

## Para seguir aprendiendo

- [Deployments](https://kubernetes.io/docs/concepts/workloads/controllers/deployment/)
- [Performing a Rolling Update](https://kubernetes.io/docs/tutorials/kubernetes-basics/update/update-intro/)
