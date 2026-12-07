# Día 7: Arquitectura de Kubernetes y tu primer cluster multi-nodo

**Hoy:** vas a armar un cluster de 3 nodos con `kind` y ver qué corre en cada uno.

## El concepto

Con Docker corres contenedores en un computador. Cuando tienes muchos contenedores y varios servidores, aparecen preguntas nuevas: en qué servidor corre cada uno, qué pasa si uno se cae, cómo se encuentran entre ellos. **Kubernetes** responde esas preguntas. Junta varios computadores en un **cluster** y tú solo le dices qué quieres que corra; él decide dónde y se encarga de que siga corriendo.

Esa es la idea central: le describes el **estado deseado** ("quiero 3 copias de mi app") y Kubernetes trabaja todo el tiempo para que el estado real se parezca a ese. Si una copia se cae, crea otra. No le das órdenes paso a paso.

Algunas palabras que vas a ver desde hoy:

- **Nodo:** cada computador del cluster. Puede ser una máquina física, una máquina virtual o, con `kind`, un contenedor.
- **Pod:** la unidad mínima que corre Kubernetes. Es uno o más contenedores que viven juntos en el mismo nodo. Mañana lo ves en detalle.
- **Namespace:** una carpeta para ordenar lo que hay en el cluster. Las piezas del propio Kubernetes viven en el namespace `kube-system`.

Un cluster tiene dos partes:

- **Control plane**: el cerebro. Decide, no corre tus apps.
  - `kube-apiserver`: la única puerta de entrada. `kubectl`, el scheduler y los kubelets hablan con él, nunca entre ellos.
  - `etcd`: la base de datos donde vive el estado del cluster, tanto lo que pediste como lo que está pasando.
  - `kube-scheduler`: elige en qué nodo cae cada Pod nuevo, según la memoria y CPU que pide el Pod y lo que le queda libre a cada nodo.
  - `kube-controller-manager`: los bucles que comparan lo que pediste con lo que hay y lo corrigen. Es el que crea otra copia cuando una se cae.
- **Nodos (workers)**: donde corren tus Pods.
  - `kubelet`: el agente del nodo. Le pregunta al API server qué Pods le tocan y le pide a containerd que los arranque.
  - `kube-proxy`: arma las reglas de red de los Services, que ves el día 10.
  - **containerd**: el runtime que viste en el día 2. Es el que de verdad crea los contenedores.

Así se conectan cuando creas un Pod: `kubectl` se lo manda al API server, que lo guarda en etcd. El scheduler ve un Pod sin nodo y le asigna uno. El kubelet de ese nodo ve que tiene un Pod nuevo y le pide a containerd que arranque sus contenedores.

Con `kind` (Kubernetes in Docker), cada nodo es un contenedor de Docker. Adentro hay un kubelet y un containerd de verdad, así que se comporta como un cluster real.

Por dentro, kind arma el cluster con **kubeadm**, la herramienta que se usa para instalar clusters en máquinas de verdad y la que aparece en la CKA. Killercoda, por ejemplo, es un cluster kubeadm sobre máquinas virtuales. kind sirve para practicar y para probar en CI; en producción vas a usar un servicio como EKS o un cluster armado con kubeadm.

Ojo con dos nombres parecidos: `kubectl` (o `k`) es la herramienta con la que le hablas al cluster desde tu terminal, y `kubelet` es el agente que corre en cada nodo.

## Manos a la obra

**1. Crea el cluster**

<!-- tabs -->
#### Codespaces o tu computador

Desde la raíz del repo, trae la carpeta de hoy, borra el cluster del Día 0 para liberar memoria y crea uno nuevo con el archivo [`kind-config.yaml`](kind-config.yaml) de esta carpeta:

```bash
git pull
kind delete cluster
kind create cluster --config dias/07-primer-cluster/kind-config.yaml --wait 2m
k wait --for=condition=Ready nodes --all --timeout=2m
```

- `git pull` trae los archivos nuevos del repo, entre ellos la carpeta de hoy.
- `kind delete cluster` borra el cluster que creaste en el Día 0, que se llama `kind`. Cada nodo de kind usa memoria, y tener dos clusters a la vez puede dejar tu Codespace sin memoria.
- `--config` le pasa a kind un archivo que describe el cluster. Ábrelo: dice que el cluster se llama `adviento`, que tiene un nodo con rol `control-plane` y dos con rol `worker`, y qué imagen usa cada uno. La imagen va con su digest, como viste el día 5, para que todos tengan exactamente la misma versión de Kubernetes.
- `--wait 2m` espera hasta 2 minutos a que el control plane esté listo. `k wait --for=condition=Ready nodes --all` espera a que **todos** los nodos, incluidos los dos workers, estén en estado `Ready`.

Son 1 control plane y 2 workers. Este cluster, `adviento`, es el que usas hasta el día 20. Si lo borras, vuelve a crearlo con este mismo comando.

#### Killercoda

Salta este paso. Ya tienes 2 nodos: `controlplane` y `node01`.
<!-- /tabs -->

**2. Mira los nodos**

<!-- tabs -->
#### Codespaces o tu computador

```bash
k get nodes -o wide
docker ps --format '{{.Names}}\t{{.Image}}'
```

`-o wide` agrega columnas a la salida: la IP de cada nodo, el sistema operativo y el runtime. `docker ps --format` muestra solo el nombre y la imagen de cada contenedor; `\t` es un tab para separarlos.

Tres nodos en `kubectl` y tres contenedores en Docker: cada nodo es un contenedor.

#### Killercoda

```bash
k get nodes -o wide
```

Dos nodos, y cada uno es una máquina virtual.
<!-- /tabs -->

Fíjate en dos columnas:

- `VERSION` es la versión del kubelet de cada nodo: `v1.37.x`.
- `CONTAINER-RUNTIME` es el runtime que usa: `containerd://2.x`.

`ROLES` dice `control-plane` en un nodo y `<none>` en los demás. Eso lo arreglas en el paso 5.

**3. Quién corre dónde**

```bash
k get pods -n kube-system -o wide
```

`-n kube-system` le dice a `kubectl` que mire en el namespace `kube-system`, donde viven las piezas del cluster. Sin `-n`, mira en `default`, que por ahora está vacío. Con `-o wide` aparece la columna `NODE`, que dice en qué nodo corre cada Pod.

- `etcd`, `kube-apiserver`, `kube-scheduler` y `kube-controller-manager` están solo en el control plane. Su nombre termina con el nombre del nodo, por ejemplo `etcd-adviento-control-plane`.
- La red del cluster tiene un Pod por nodo. En kind son `kube-proxy` y `kindnet`; en Killercoda es `cilium`, que también reemplaza a `kube-proxy`.
- `coredns` es el DNS del cluster, el que permite que un Pod encuentre a otro por su nombre. Lo usas el día 10.

**4. Pregúntale al API server cómo está**

```bash
k get --raw='/readyz?verbose' | tail -3
k cluster-info
```

- `k get --raw` le hace una petición directa al API server, sin que `kubectl` la interprete. `/readyz` es la ruta donde el API server dice si está listo, y `?verbose` pide el detalle de cada revisión. `tail -3` muestra solo las 3 últimas líneas, donde tiene que aparecer `readyz check passed`.
- `k cluster-info` muestra la dirección del API server. En kind es `https://127.0.0.1` con un puerto: el API server corre dentro del contenedor del control plane, y Docker lo publica en tu computador.

**5. Ponle rol a los workers**

`ROLES` sale `<none>` en los workers. Esa columna sale de un **label**, una etiqueta `clave=valor` que se le pone a cualquier objeto de Kubernetes. Kubernetes muestra como rol lo que viene después de `node-role.kubernetes.io/` en la clave:

<!-- tabs -->
#### Codespaces o tu computador

```bash
k label node adviento-worker adviento-worker2 node-role.kubernetes.io/worker=
k get nodes
```

#### Killercoda

El worker se llama `node01`:

```bash
k label node node01 node-role.kubernetes.io/worker=
k get nodes
```
<!-- /tabs -->

El `=` sin nada después significa que el label tiene un valor vacío. Para este label solo importa la clave. Ahora los workers dicen `worker` en `ROLES`.

**Verifica:**

```bash
codeanding verify 7
```

## Reto extra: los static pods

El scheduler también es un Pod, pero nadie lo programó: el kubelet del control plane lo arranca solo, leyendo un archivo. Eso es un **static pod**.

<!-- tabs -->
#### Codespaces o tu computador

1. Entra al control plane con `docker exec -it adviento-control-plane bash` y encuentra **en qué carpeta** el kubelet busca los static pods. Está en su config.
2. Lista con `crictl` los contenedores del control plane y compáralos con esa carpeta.
3. Crea tu propio static pod llamado `estatico` (imagen `nginx:1.30-alpine`) en **`adviento-worker`**, sin `kubectl apply`.
4. Bórralo con `k delete pod` y fíjate qué pasa y por qué.
5. Bonus: saca el manifiesto del scheduler de su carpeta, crea un Pod y mira en qué estado queda. Después déjalo todo como estaba.

Pistas:
- La config del kubelet está en `/var/lib/kubelet/config.yaml`. Busca una clave que hable de una ruta.
- Dentro del nodo no hay `docker`: los contenedores se ven con `crictl`, el cliente de containerd del día 2.
- `k run estatico --image=nginx:1.30-alpine --dry-run=client -o yaml` escribe el YAML de un Pod sin crearlo. Guárdalo en un archivo.
- `docker cp archivo adviento-worker:/ruta/` copia un archivo de tu computador a un contenedor, en este caso al nodo.

#### Killercoda

1. Tu terminal ya está en el control plane. Encuentra **en qué carpeta** el kubelet busca los static pods. Está en su config.
2. Lista con `crictl` los contenedores del control plane y compáralos con esa carpeta.
3. Crea tu propio static pod llamado `estatico` (imagen `nginx:1.30-alpine`) en el worker **`node01`**, sin `kubectl apply`. Entras a él con `ssh node01`.
4. Bórralo con `k delete pod` y fíjate qué pasa y por qué.
5. Bonus: saca el manifiesto del scheduler de su carpeta, crea un Pod y mira en qué estado queda. Después déjalo todo como estaba.

Pistas:
- La config del kubelet está en `/var/lib/kubelet/config.yaml`. Busca una clave que hable de una ruta.
- Los contenedores del nodo se ven con `crictl`, el cliente de containerd del día 2.
- `k run estatico --image=nginx:1.30-alpine --dry-run=client -o yaml` escribe el YAML de un Pod sin crearlo. Guárdalo en un archivo y cópialo a `node01` con `scp`.
<!-- /tabs -->

En `kubectl`, un static pod tiene un dueño raro: mira sus `ownerReferences`.

```bash
codeanding verify 7 --extra
```

## Para seguir aprendiendo

- [Componentes de Kubernetes](https://kubernetes.io/docs/concepts/overview/components/)
- [Static Pods](https://kubernetes.io/docs/tasks/configure-pod-container/static-pod/)
