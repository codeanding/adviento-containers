# Día 19: Troubleshooting y probes

Hoy vas a diagnosticar un Pod que se cae y otro que nunca recibe tráfico, y vas a entrar a un contenedor que no tiene shell. Es un día liviano.

## El concepto

Cuando algo falla en Kubernetes, casi siempre sales adelante con el mismo orden: primero `k get`, para ver el estado; después `k describe`, para leer los **Events** que aparecen al final; y por último `k logs`, para ver lo que imprimió la app.

Hay dos síntomas que vas a ver muchas veces:

- **CrashLoopBackOff** significa que el contenedor arranca, muere, y Kubernetes lo vuelve a intentar, esperando cada vez un poco más entre intentos. Mientras espera, `k logs` muestra la salida del intento que murió. Si el contenedor ya volvió a arrancar, la salida del intento anterior está en `k logs --previous`.
- **Running pero 0/1** significa que el contenedor está vivo, pero Kubernetes no lo considera listo.

Ese segundo caso tiene que ver con las **probes**, unas preguntas que el kubelet le hace al contenedor cada cierto tiempo:

- La **readinessProbe** pregunta "¿puedes recibir tráfico?". Si falla, el Pod sigue vivo, pero sale de los endpoints del Service, así que no le llega ninguna petición.
- La **livenessProbe** pregunta "¿sigues vivo?". Si falla, el kubelet reinicia el contenedor. Una liveness mal configurada puede crear un CrashLoop que antes no existía.

Por último, muchas imágenes, como la nuestra, son *distroless*: no traen shell ni herramientas, así que no puedes entrar con `k exec -- sh`. Para eso existe **`kubectl debug`**, que agrega al Pod un **contenedor efímero**, un contenedor temporal con las herramientas que tu imagen no trae.

## Manos a la obra

> [!NOTE]
> En Killercoda no tienes el repo, así que primero clónalo con `git clone https://github.com/codeanding/adviento-containers` y entra a la carpeta `adviento-containers`.

```bash
k create ns dia19
k config set-context --current --namespace=dia19
cd dias/19-troubleshooting
```

Creamos un namespace propio, lo dejamos por defecto y entramos a la carpeta del día.

**1. Un Pod que se cae**

```bash
k run choca --image=TU_USUARIO/adviento-app:v1 --env=PORT=ocho-mil
k get pod choca -w        # Error, CrashLoopBackOff. Sal con Ctrl+C
k describe pod choca | grep -A4 "Last State"
k logs choca
k get events --sort-by=.lastTimestamp | tail -5
```

- `--env=PORT=ocho-mil` le pasa a la app una variable `PORT` con un valor que no es un número. Si no tienes tu imagen del día 5, usa la imagen de respaldo `ghcr.io/codeanding/adviento-app:v1`.
- Con `-w` vas a ver cómo el estado pasa de `Error` a `CrashLoopBackOff` y cómo sube la columna `RESTARTS`.
- `grep -A4 "Last State"` muestra la sección `Last State` de `describe` y las 4 líneas que siguen. Ahí está cómo terminó el último intento: `Terminated`, con `Reason: Error` y `Exit Code: 1`.
- `k logs choca` muestra lo que imprimió la app antes de morir.
- `k get events --sort-by=.lastTimestamp | tail -5` muestra los 5 eventos más recientes del namespace. El último es un `BackOff`, que significa que Kubernetes está esperando para volver a intentarlo.

En los logs vas a ver `listen tcp: lookup tcp/ocho-mil: unknown port`. La app intentó escuchar en un puerto llamado `ocho-mil`, que no existe. El problema era la configuración, no la imagen. Para arreglarlo, borra el Pod y créalo con el valor correcto:

```bash
k delete pod choca
k run choca --image=TU_USUARIO/adviento-app:v1 --env=PORT=8080
```

**2. Un Pod que nunca recibe tráfico**

Revisa [`web.yaml`](web.yaml). Es un Deployment `web` con 2 réplicas, con una readinessProbe que pregunta por `/healthz`, y un Service `web` que envía el tráfico al puerto 8080. Cambia `TU_USUARIO` por tu usuario y aplícalo:

```bash
k apply -f web.yaml
k get pods -l app=web      # Running, pero 0/1
k describe svc web | grep Endpoints    # vacío
k describe pod -l app=web | grep -i readiness
```

- Los Pods están en `Running`, pero la columna `READY` dice `0/1`.
- En la salida de `k describe svc web`, la línea `Endpoints` está vacía. El Service no tiene a quién enviarle tráfico, porque solo incluye los Pods listos.
- `k describe pod -l app=web | grep -i readiness` muestra la configuración de la probe de cada Pod: `http-get http://:3000/healthz`.

Ahí está el problema: la probe pregunta en el puerto 3000, pero la app escucha en el 8080. Si quieres ver el error mismo, `k describe pod` con el nombre de un Pod muestra al final el evento `Readiness probe failed` con un `connection refused`. Corrige el puerto en el Deployment:

```bash
k edit deploy web          # readinessProbe.httpGet.port: 8080
k rollout status deploy web
k describe svc web | grep Endpoints    # dos IPs
```

- `k edit deploy web` abre el Deployment en tu editor. Busca `readinessProbe`, cambia `port: 3000` por `port: 8080`, guarda y cierra. Kubernetes aplica el cambio al cerrar el editor.
- Como cambiaste el template, el Deployment crea Pods nuevos, y `k rollout status` espera a que estén listos.
- Ahora la línea `Endpoints` muestra dos IPs con el puerto 8080, una por cada Pod.

**3. Entra a un contenedor sin shell**

Antes de seguir, corre `k get pods -l app=web` y espera a que queden solo los 2 Pods nuevos. Justo después del rollout, los Pods viejos pueden seguir apareciendo unos segundos mientras terminan, y el comando de abajo podría elegir uno de ellos.

```bash
POD=$(k get pod -l app=web -o jsonpath='{.items[0].metadata.name}')
k exec -it $POD -- sh      # no hay sh: es distroless
k debug -it $POD --image=busybox:1.38 --target=app --profile=general -- sh
```

- La primera línea guarda en la variable `POD` el nombre del primer Pod de `web`.
- `k exec -it $POD -- sh` intenta abrir una shell, y la salida termina en `exec: "sh": executable file not found in $PATH`. La imagen es distroless y no trae `sh`.
- `k debug -it $POD --image=busybox:1.38` agrega al Pod un contenedor efímero con busybox, que sí trae shell y herramientas, y te deja dentro de él.
- `--target=app` hace que el contenedor efímero comparta el espacio de procesos del contenedor `app`, así puedes ver sus procesos.
- `--profile=general` elige el perfil de permisos del contenedor efímero. Hoy `general` es el perfil por defecto, pero lo escribimos igual para que quede claro cuál se usa.

Dentro del contenedor efímero:

```sh
ps                          # ves el proceso /app de la app (PID 1)
wget -qO- localhost:8080/healthz
ls /proc/1/root/            # el filesystem del contenedor de la app
exit
```

- `ps` muestra el proceso `/app` como PID 1, corriendo con el usuario `65532`. Es la app del otro contenedor, que ves gracias a `--target`.
- `wget -qO- localhost:8080/healthz` le pregunta a la app por su salud, y la respuesta es `ok`. Los contenedores de un Pod comparten la red, así que `localhost` es la misma app.
- `ls /proc/1/root/` muestra el sistema de archivos del contenedor de la app, entrando por su proceso. Ahí vas a ver el binario `app`.

El contenedor efímero queda en el Pod hasta que el Pod muere, y no se puede quitar. Lo puedes ver con `k get pod $POD -o jsonpath='{.spec.ephemeralContainers[*].name}'`, que muestra un nombre como `debugger-xxxxx`.

**Verifica:**

```bash
codeanding verify 19
```

## Reto extra: el Pod terco

[`terco.yaml`](terco.yaml) crea un Pod que **nunca** pasa a Ready. Cambia `TU_USUARIO` y aplícalo:

```bash
k apply -f terco.yaml
```

Haz que `terco` quede Ready (condición `Ready=True`) **sin borrar probes, contenedores ni el ConfigMap**. Hay más de una falla, y una de ellas no se ve en `k get pod`.

Pistas:
- Un Pod que muestra `2/2` en `READY` puede no estar Ready. Mira `k get pod terco -o wide` y las `conditions` del Pod.
- Casi nada del spec de un Pod se puede cambiar en caliente. Corrige el YAML y recrea con `k replace --force -f terco.yaml`.
- `envFrom` carga las variables al arrancar el contenedor. Si cambias el ConfigMap, el Pod viejo no se entera.
- `k explain pod.spec.readinessGates`. Una condición también se puede escribir con `k patch ... --subresource=status`.

```bash
codeanding verify 19 --extra
```

> [!TIP]
> Al terminar, vuelve al namespace `default`: `k config set-context --current --namespace=default`.

## Para seguir aprendiendo

- [Debug Running Pods](https://kubernetes.io/docs/tasks/debug/debug-application/debug-running-pod/)
- [Liveness, Readiness y Startup Probes](https://kubernetes.io/docs/concepts/configuration/liveness-readiness-startup-probes/)
