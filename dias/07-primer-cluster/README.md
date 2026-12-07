# Día 7: Arquitectura de Kubernetes y tu primer cluster multi-nodo

¡Empezamos la semana de Kubernetes! Hoy vas a armar un cluster de 3 nodos con `kind` y vamos a ver qué corre en cada uno.

## El concepto

Con Docker corres contenedores en un computador. Pero cuando tienes muchos contenedores repartidos en varios servidores, empiezan a aparecer preguntas nuevas. ¿En qué servidor corre cada uno? ¿Qué pasa si uno se cae? ¿Cómo se encuentran entre ellos? Kubernetes se encarga justamente de eso. Junta varios computadores en un cluster, tú le dices qué quieres que corra y Kubernetes decide dónde ponerlo y se preocupa de que siga corriendo.

La idea más importante es que no le das órdenes paso a paso. Le describes el estado que quieres (por ejemplo, "quiero 3 copias de mi app") y Kubernetes trabaja todo el tiempo para que lo que está corriendo se parezca a eso. Si una copia se cae, crea otra.

Antes de seguir, te dejo algunas palabras que vamos a usar mucho desde hoy:

- Un **nodo** es cada computador del cluster. Puede ser una máquina física, una máquina virtual o, en el caso de `kind`, un contenedor.
- Un **Pod** es lo más pequeño que corre Kubernetes, y tiene uno o más contenedores que viven juntos en el mismo nodo. Mañana lo vemos en detalle.
- Un **namespace** funciona como una carpeta para ordenar lo que hay en el cluster. Las piezas del propio Kubernetes viven en el namespace `kube-system`.

Un cluster tiene dos partes. La primera es el **control plane**, que toma las decisiones pero no corre tus apps. Está formado por:

- `kube-apiserver`, la única puerta de entrada al cluster. `kubectl`, el scheduler y los kubelets hablan siempre con él y nunca entre ellos.
- `etcd`, la base de datos donde se guarda el estado del cluster, tanto lo que pediste como lo que está pasando.
- `kube-scheduler`, que elige en qué nodo va cada Pod nuevo. Para eso mira cuánta memoria y CPU pide el Pod y cuánto le queda libre a cada nodo.
- `kube-controller-manager`, que corre unos bucles que comparan lo que pediste con lo que hay y lo corrigen. Es el que crea otra copia cuando una se cae.

La segunda parte son los **nodos workers**, donde corren tus Pods. En cada uno hay:

- `kubelet`, el agente del nodo. Le pregunta al API server qué Pods le tocan y le pide a containerd que los arranque.
- `kube-proxy`, que arma las reglas de red de los Services (los vemos el día 10).
- containerd, el runtime que conocimos el día 2 y que es el que realmente crea los contenedores.

Veamos cómo se conectan cuando creas un Pod. `kubectl` se lo manda al API server, que lo guarda en etcd. El scheduler ve que hay un Pod sin nodo y le asigna uno. Después, el kubelet de ese nodo nota que tiene un Pod nuevo y le pide a containerd que arranque sus contenedores.

Con `kind` (Kubernetes in Docker) cada nodo es un contenedor de Docker. Adentro hay un kubelet y un containerd de verdad, así que se comporta igual que un cluster real.

Por dentro, kind arma el cluster con kubeadm, la herramienta que se usa para instalar clusters en máquinas de verdad (y la misma que aparece en la CKA). Killercoda, por ejemplo, es un cluster kubeadm sobre máquinas virtuales. kind es ideal para practicar y para hacer pruebas en CI, pero en producción vas a usar un servicio como EKS o un cluster armado con kubeadm.

Ojo con dos nombres que se parecen mucho. `kubectl` (o `k`) es la herramienta que usas desde tu terminal para hablar con el cluster, mientras que `kubelet` es el agente que corre en cada nodo.

## Manos a la obra

**1. Crea el cluster**

<!-- tabs -->
#### Codespaces o tu computador

Desde la raíz del repo, vamos a traer la carpeta de hoy, borrar el cluster del Día 0 para liberar memoria y crear uno nuevo con el archivo [`kind-config.yaml`](kind-config.yaml) de esta carpeta:

```bash
git pull
kind delete cluster
kind create cluster --config dias/07-primer-cluster/kind-config.yaml --wait 2m
k wait --for=condition=Ready nodes --all --timeout=2m
```

- `git pull` trae los archivos nuevos del repo, entre ellos la carpeta de hoy.
- `kind delete cluster` borra el cluster que creaste en el Día 0, que se llama `kind`. Cada nodo de kind usa memoria, y con dos clusters a la vez tu Codespace se puede quedar sin memoria.
- `--config` le pasa a kind un archivo que describe el cluster. Te recomiendo abrirlo. Ahí vas a ver que el cluster se llama `adviento`, que tiene un nodo con rol `control-plane` y dos con rol `worker`, y qué imagen usa cada uno. La imagen va con su digest, como vimos el día 5, para que todas las personas tengan exactamente la misma versión de Kubernetes.
- `--wait 2m` espera hasta 2 minutos a que el control plane esté listo, y `k wait --for=condition=Ready nodes --all` espera a que todos los nodos, incluidos los dos workers, estén en estado `Ready`.

En total son 1 control plane y 2 workers. Vamos a usar este cluster, `adviento`, hasta el día 20. Si en algún momento lo borras, puedes volver a crearlo con este mismo comando.

#### Killercoda

Puedes saltarte este paso, porque ya tienes 2 nodos, `controlplane` y `node01`.
<!-- /tabs -->

**2. Mira los nodos**

<!-- tabs -->
#### Codespaces o tu computador

```bash
k get nodes -o wide
docker ps --format '{{.Names}}\t{{.Image}}'
```

`-o wide` agrega más columnas a la salida, como la IP de cada nodo, el sistema operativo y el runtime. `docker ps --format` muestra solo el nombre y la imagen de cada contenedor, separados por un tab (`\t`).

Vas a ver tres nodos en `kubectl` y tres contenedores en Docker, porque cada nodo es un contenedor.

#### Killercoda

```bash
k get nodes -o wide
```

Vas a ver dos nodos, y cada uno es una máquina virtual.
<!-- /tabs -->

Fíjate en la columna `VERSION`, que muestra la versión del kubelet de cada nodo (`v1.37.x`), y en `CONTAINER-RUNTIME`, que muestra el runtime que usa (`containerd://2.x`).

En la columna `ROLES` un nodo dice `control-plane` y los demás dicen `<none>`. No te preocupes, eso lo arreglamos en el paso 5.

**3. Qué corre en cada nodo**

```bash
k get pods -n kube-system -o wide
```

Con `-n kube-system` le pedimos a `kubectl` que mire en el namespace `kube-system`, donde viven las piezas del cluster. Si no pones `-n`, mira en `default`, que por ahora está vacío. Con `-o wide` aparece además la columna `NODE`, que indica en qué nodo corre cada Pod.

- `etcd`, `kube-apiserver`, `kube-scheduler` y `kube-controller-manager` están solo en el control plane. Su nombre termina con el nombre del nodo, por ejemplo `etcd-adviento-control-plane`.
- La red del cluster tiene un Pod en cada nodo. En kind son `kube-proxy` y `kindnet`, y en Killercoda es `cilium`, que también reemplaza a `kube-proxy`.
- `coredns` es el DNS del cluster y permite que un Pod encuentre a otro por su nombre. Lo vamos a usar el día 10.

**4. Revisa el estado del API server**

```bash
k get --raw='/readyz?verbose' | tail -3
k cluster-info
```

- `k get --raw` hace una petición directa al API server, sin que `kubectl` interprete el resultado. La ruta `/readyz` indica si el API server está listo, y `?verbose` agrega el detalle de cada revisión. Con `tail -3` vemos solo las 3 últimas líneas, y ahí debería aparecer `readyz check passed`.
- `k cluster-info` muestra la dirección del API server. En kind es `https://127.0.0.1` con un puerto, porque el API server corre dentro del contenedor del control plane y Docker publica ese puerto en tu computador.

**5. Ponle rol a los workers**

Los workers tienen `<none>` en `ROLES` porque esa columna se arma a partir de un label, que es una etiqueta `clave=valor` que se le puede poner a cualquier objeto de Kubernetes. Kubernetes muestra como rol lo que viene después de `node-role.kubernetes.io/` en la clave, así que basta con agregar ese label:

<!-- tabs -->
#### Codespaces o tu computador

```bash
k label node adviento-worker adviento-worker2 node-role.kubernetes.io/worker=
k get nodes
```

#### Killercoda

Acá el worker se llama `node01`:

```bash
k label node node01 node-role.kubernetes.io/worker=
k get nodes
```
<!-- /tabs -->

El `=` sin nada después significa que el label tiene un valor vacío, porque en este caso solo importa la clave. Si vuelves a mirar los nodos, ahora los workers dicen `worker` en `ROLES`.

**Verifica:**

```bash
codeanding verify 7
```

## Reto extra: los static pods

¿Sabías que el scheduler también es un Pod? Lo curioso es que nadie lo programó. El kubelet del control plane lo arranca por su cuenta a partir de un archivo, y a eso se le llama static pod.

<!-- tabs -->
#### Codespaces o tu computador

1. Entra al control plane con `docker exec -it adviento-control-plane bash` y encuentra en qué carpeta busca el kubelet los static pods. La respuesta está en su config.
2. Lista con `crictl` los contenedores del control plane y compáralos con esa carpeta.
3. Crea tu propio static pod llamado `estatico` (imagen `nginx:1.30-alpine`) en `adviento-worker`, sin usar `kubectl apply`.
4. Bórralo con `k delete pod` y fíjate qué pasa y por qué.
5. Bonus: saca el manifiesto del scheduler de su carpeta, crea un Pod y mira en qué estado queda. Después déjalo todo como estaba.

Pistas:
- La config del kubelet está en `/var/lib/kubelet/config.yaml`. Busca una clave que hable de una ruta.
- Dentro del nodo no hay `docker`, así que los contenedores se ven con `crictl`, el cliente de containerd del día 2.
- `k run estatico --image=nginx:1.30-alpine --dry-run=client -o yaml` escribe el YAML de un Pod sin crearlo. Guárdalo en un archivo.
- `docker cp archivo adviento-worker:/ruta/` copia un archivo de tu computador a un contenedor, en este caso al nodo.

#### Killercoda

1. Tu terminal ya está en el control plane. Encuentra en qué carpeta busca el kubelet los static pods. La respuesta está en su config.
2. Lista con `crictl` los contenedores del control plane y compáralos con esa carpeta.
3. Crea tu propio static pod llamado `estatico` (imagen `nginx:1.30-alpine`) en el worker `node01`, sin usar `kubectl apply`. Para entrar a ese nodo usa `ssh node01`.
4. Bórralo con `k delete pod` y fíjate qué pasa y por qué.
5. Bonus: saca el manifiesto del scheduler de su carpeta, crea un Pod y mira en qué estado queda. Después déjalo todo como estaba.

Pistas:
- La config del kubelet está en `/var/lib/kubelet/config.yaml`. Busca una clave que hable de una ruta.
- Los contenedores del nodo se ven con `crictl`, el cliente de containerd del día 2.
- `k run estatico --image=nginx:1.30-alpine --dry-run=client -o yaml` escribe el YAML de un Pod sin crearlo. Guárdalo en un archivo y cópialo a `node01` con `scp`.
<!-- /tabs -->

Un último detalle: en `kubectl`, el dueño de un static pod es bastante particular. Revisa sus `ownerReferences` y vas a ver por qué.

```bash
codeanding verify 7 --extra
```

## Para seguir aprendiendo

- [Componentes de Kubernetes](https://kubernetes.io/docs/concepts/overview/components/)
- [Static Pods](https://kubernetes.io/docs/tasks/configure-pod-container/static-pod/)
