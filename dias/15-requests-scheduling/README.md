# Día 15: Requests, limits y dónde cae tu Pod

Hoy le vamos a decir a Kubernetes cuánto necesita tu app, le vamos a cambiar la CPU a un Pod sin reiniciarlo y vas a decidir en qué nodo cae cada Pod.

## El concepto

Cada contenedor puede declarar dos números para la CPU y la memoria.

- Los **requests** son lo que el scheduler reserva para tu Pod. Antes de ubicarlo, busca un nodo que tenga ese espacio libre. Si ninguno lo tiene, el Pod se queda en `Pending` esperando.
- Los **limits** son el techo. Si el contenedor intenta usar más CPU que su límite, Kubernetes lo frena (a eso se le llama *throttling*), pero sigue corriendo. Si usa más memoria que su límite, el sistema lo mata y el Pod muestra `OOMKilled`.

Según cómo pongas esos números, cada Pod recibe una **clase QoS** (calidad de servicio). Cuando un nodo se queda sin memoria, Kubernetes saca primero a los Pods de la clase más baja.

- **BestEffort** es la más baja: el Pod no tiene requests ni limits.
- **Burstable** es la intermedia: tiene requests, pero sus limits son mayores o no tiene limits.
- **Guaranteed** es la más alta: requests y limits son iguales, en CPU y en memoria, en todos sus contenedores.

Hasta hace poco, para cambiar la CPU o la memoria de un Pod había que borrarlo y crear otro. Desde Kubernetes 1.35 existe el **cambio en caliente** (*in-place resize*): con el subrecurso `resize` cambias los recursos de un Pod que está corriendo, sin recrearlo.

La otra mitad del día es decidir dónde cae cada Pod. El día 14 ya vimos un **taint**, una marca en un nodo que aleja a los Pods, y una **toleration**, el permiso de un Pod para ignorar esa marca. Ojo, que una toleration **permite** entrar al nodo, pero no **obliga** a hacerlo. Para pedir un nodo específico se usa **node affinity**, una regla en el Pod que dice "quiero caer en un nodo con este label". Para dedicar un nodo a ciertas cargas se usan los dos juntos: el taint aleja al resto y la affinity atrae a las cargas que sí van ahí.

## Manos a la obra

Hoy usamos la imagen del día 5, `TU_USUARIO/adviento-app:v1`.

> [!TIP]
> Si no hiciste el día 5, o si tus Pods quedan en `ErrImagePull`, usa la imagen de respaldo `ghcr.io/codeanding/adviento-app:v1` en todos los comandos de hoy.

```bash
k create ns dia15
k config set-context --current --namespace=dia15
```

Igual que el día 14, `set-context --current --namespace=dia15` deja `dia15` como namespace por defecto, así no tienes que escribir `-n dia15` en cada comando.

**1. Conoce las tres clases de QoS**

```bash
k create deploy web --image=TU_USUARIO/adviento-app:v1 --replicas=2
k get pods -o custom-columns=NAME:.metadata.name,QOS:.status.qosClass     # BestEffort

k set resources deploy web --requests=cpu=100m,memory=32Mi
k rollout status deploy web
k get pods -o custom-columns=NAME:.metadata.name,QOS:.status.qosClass     # Burstable

k set resources deploy web --limits=cpu=100m,memory=32Mi
k rollout status deploy web
k get pods -o custom-columns=NAME:.metadata.name,QOS:.status.qosClass     # Guaranteed
```

- `-o custom-columns=NAME:.metadata.name,QOS:.status.qosClass` arma una tabla con las columnas que tú eliges. Cada columna es `TÍTULO:ruta-del-campo`, y aquí mostramos el nombre del Pod y su clase QoS.
- `k set resources deploy web` cambia los recursos del template del Deployment. `--requests=cpu=100m,memory=32Mi` pide una décima de CPU (`100m` son 100 milicores) y 32 MiB de memoria.
- Primero el Pod queda **Burstable**, porque tiene requests pero no limits. Cuando agregas `--limits` con los mismos valores, queda **Guaranteed**.

Cada `set resources` cambia el template, así que el Deployment crea Pods nuevos. Por eso, durante unos segundos, en la salida vas a ver Pods viejos con la clase anterior en estado `Terminating`.

**2. Crea un Pod que no cabe**

```bash
k run glotona --image=TU_USUARIO/adviento-app:v1 \
  --overrides='{"spec":{"containers":[{"name":"glotona","image":"TU_USUARIO/adviento-app:v1","resources":{"requests":{"cpu":"64"}}}]}}'
k get pod glotona
k describe pod glotona | tail -3
```

- `k run` no tiene un flag para los recursos, así que usamos `--overrides`, que mezcla un pedazo de JSON con el Pod que genera `k run`. Aquí pide 64 CPUs.
- `k describe pod glotona | tail -3` muestra las últimas 3 líneas, donde están los eventos.

El Pod queda en `Pending`, y en los eventos vas a ver `Insufficient cpu`, porque ningún nodo tiene 64 CPUs libres. El Pod no falla, sino que espera para siempre a que aparezca espacio. Bórralo con `k delete pod glotona`.

**3. Dale más CPU sin reiniciarlo**

```bash
k run elastica --image=TU_USUARIO/adviento-app:v1 --dry-run=client -o yaml \
  | k set resources --local -f - --requests=cpu=100m,memory=32Mi --limits=cpu=100m,memory=32Mi -o yaml \
  | k apply -f -
k get pod elastica -o jsonpath='{.status.qosClass}{"\n"}'
```

Este comando son tres pasos unidos con `|`, que pasa la salida de uno como entrada del siguiente:

1. `k run ... --dry-run=client -o yaml` genera el YAML del Pod sin crearlo.
2. `k set resources --local -f -` le agrega los recursos. `--local` hace el cambio solo en el YAML, sin hablar con el cluster, y `-f -` significa "lee el YAML de la entrada".
3. `k apply -f -` crea el Pod con ese YAML.

Como requests y limits son iguales, la salida del último comando es `Guaranteed`. Ahora intenta cambiar la CPU de la forma de siempre:

```bash
k patch pod elastica -p '{"spec":{"containers":[{"name":"elastica","resources":{"requests":{"cpu":"300m"},"limits":{"cpu":"300m"}}}]}}'
```

La salida empieza con `Forbidden: pod updates may not change fields other than...`. Casi nada de un Pod se puede cambiar después de crearlo. Ahora prueba con el subrecurso `resize`:

```bash
k patch pod elastica --subresource resize \
  -p '{"spec":{"containers":[{"name":"elastica","resources":{"requests":{"cpu":"300m"},"limits":{"cpu":"300m"}}}]}}'
k get pod elastica -o jsonpath='{.status.containerStatuses[0].resources}{"\n"}'
k get pod elastica    # RESTARTS 0
```

- `--subresource resize` envía el mismo cambio, pero a una parte del Pod que sí acepta cambios de recursos.
- El `jsonpath` muestra los recursos que el contenedor tiene aplicados en este momento, que ahora son `300m` de CPU.
- En la salida de `k get pod elastica`, la columna `RESTARTS` sigue en 0. La CPU cambió y el contenedor no se reinició.

Lo que no puedes hacer con un resize es cambiar la clase QoS. Prueba poner un limit distinto del request y vas a ver `Pod QOS Class may not change as a result of resizing`.

> [!NOTE]
> Si haces resize a un Pod de un Deployment, el cambio dura lo que dure ese Pod. El próximo Pod nace con lo que diga el template del Deployment.

**4. Dedica un nodo**

Imagina que `adviento-worker2` tiene una GPU y quieres que solo entren las cargas que la usan:

```bash
k taint node adviento-worker2 dedicado=gpu:NoSchedule
k label node adviento-worker2 gpu=true
k scale deploy web --replicas=4
k get pods -o wide    # los Pods nuevos caen en adviento-worker
```

- `k taint node adviento-worker2 dedicado=gpu:NoSchedule` pone un taint con clave `dedicado`, valor `gpu` y efecto `NoSchedule`, que significa "no ubiques Pods nuevos aquí si no lo toleran".
- `k label node adviento-worker2 gpu=true` le pone un label al nodo, para que la affinity lo pueda encontrar.
- `k scale` sube `web` a 4 réplicas, y con `-o wide` ves en la columna `NODE` que los Pods nuevos caen en `adviento-worker`.

> [!NOTE]
> En Killercoda los nodos se llaman `controlplane` y `node01`. Usa `node01` donde dice `adviento-worker2`, y vas a ver que los Pods nuevos caen en `controlplane`, porque ahí no tiene taint.

Los Pods que ya estaban en `adviento-worker2` siguen ahí, porque `NoSchedule` solo afecta a los Pods nuevos. Para desalojar también a los que ya están, existe el efecto `NoExecute`.

Ahora vamos a crear un Pod `gpu` que **tolere** el taint y **pida** el nodo con el label. Genera el YAML y revisa la documentación del campo:

```bash
k run gpu --image=TU_USUARIO/adviento-app:v1 --dry-run=client -o yaml > gpu.yaml
k explain pod.spec.affinity.nodeAffinity.requiredDuringSchedulingIgnoredDuringExecution
```

El nombre largo dice cómo funciona la regla: es obligatoria al momento de ubicar el Pod (*required during scheduling*), pero si después cambian los labels del nodo, el Pod no se mueve (*ignored during execution*).

Agrega esto en `gpu.yaml`, dentro de `spec` y al mismo nivel que `containers`:

```yaml
  tolerations:
  - key: dedicado
    operator: Equal
    value: gpu
    effect: NoSchedule
  affinity:
    nodeAffinity:
      requiredDuringSchedulingIgnoredDuringExecution:
        nodeSelectorTerms:
        - matchExpressions:
          - key: gpu
            operator: In
            values: ["true"]
```

- La toleration usa `operator: Equal`, así que solo tolera el taint si la clave es `dedicado` y el valor es exactamente `gpu`.
- La affinity pide un nodo cuyo label `gpu` tenga alguno de los valores de la lista, en este caso `"true"`. Va entre comillas porque, sin ellas, YAML lo leería como un booleano y no como texto.

```bash
k apply -f gpu.yaml
k get pod gpu -o wide    # adviento-worker2
```

Prueba quitar la `affinity` y recrear el Pod varias veces. A veces va a caer en `adviento-worker`, porque la toleration sola no basta para llevarlo al nodo dedicado.

Al final, quita el taint, porque el reto extra lo necesita así: `k taint node adviento-worker2 dedicado-`. El `-` al final del nombre del taint significa "quítalo".

**Verifica:**

```bash
codeanding verify 15
```

## Reto extra: reparto parejo entre nodos

> [!NOTE]
> Este reto necesita dos nodos worker, así que no se puede hacer en Killercoda, que tiene uno solo. Hazlo en Codespaces o en local.

Crea un Deployment `repartido` con 4 réplicas de tu imagen que cumpla lo siguiente:

1. Exactamente **2 Pods en `adviento-worker`** y **2 en `adviento-worker2`**.
2. Ninguno en el control plane.
3. Si un nodo ya tiene un Pod más que el otro, el siguiente **no puede** caer ahí, y prefiere quedar en `Pending` antes que desbalancear el reparto.
4. Después de `k rollout restart deploy repartido`, el reparto sigue siendo 2 y 2.

No vale usar `nodeName`, `nodeSelector` ni affinity, solo `topologySpreadConstraints`.

Pistas:
- `k explain pod.spec.topologySpreadConstraints`. Fíjate en `maxSkew`, `whenUnsatisfiable` y `topologyKey`.
- Si 2 réplicas quedan en `Pending` y el evento habla de "topology spread constraints", cuenta cuántos nodos ve el scheduler como dominio. ¿El control plane cuenta? Busca `nodeTaintsPolicy`.
- Si después del restart queda 3 y 1, el scheduler contó también los Pods viejos que estaban terminando. Busca `matchLabelKeys`.

```bash
codeanding verify 15 --extra
```

> [!TIP]
> Al terminar, vuelve al namespace `default`: `k config set-context --current --namespace=default`.

## Para seguir aprendiendo

- [Resize de CPU y memoria en caliente](https://kubernetes.io/docs/tasks/configure-pod-container/resize-container-resources/)
- [Pod Topology Spread Constraints](https://kubernetes.io/docs/concepts/scheduling-eviction/topology-spread-constraints/)
