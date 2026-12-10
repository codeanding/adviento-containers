# Día 10: Services, DNS y NetworkPolicy

Hoy le vamos a dar un nombre estable a tu app, la vas a encontrar por DNS desde otro namespace y vas a decidir quién puede conectarse a ella.

## El concepto

Los Pods son desechables. Cuando un Deployment reemplaza uno, el Pod nuevo tiene otra IP, así que no tiene sentido que otra app guarde la IP de un Pod para conectarse. Para eso existe el **Service**. Un Service tiene una IP virtual y un nombre que no cambian, y reparte el tráfico entre todos los Pods que coinciden con su **selector** de labels (el mismo mecanismo que usa el ReplicaSet que vimos ayer).

Hay tres tipos de Service que vas a ver seguido:

- **ClusterIP** es el tipo por defecto. Solo se puede usar desde dentro del cluster, y es el que vas a usar casi siempre para que tus apps se hablen entre ellas.
- **NodePort** abre además un puerto en cada nodo, entre el 30000 y el 32767. Lo que llega a ese puerto en cualquier nodo se envía a los Pods del Service.
- **LoadBalancer** le pide un balanceador de carga a la nube (en AWS, por ejemplo, un Network Load Balancer). En kind no hay nube, así que lo dejamos para el día 17.

¿Y cómo sabe el Service a qué Pods enviar el tráfico? Kubernetes mantiene una lista con las IPs de los Pods listos que coinciden con el selector, y la guarda en objetos llamados **EndpointSlices**. Cuando un Pod aparece o desaparece, la lista se actualiza sola. Quizás veas en tutoriales antiguos el objeto `Endpoints`, pero está deprecado desde la 1.33.

Además, CoreDNS (el DNS del cluster que vimos el día 7) le da a cada Service un nombre con la forma `<servicio>.<namespace>.svc.cluster.local`. Desde un Pod del mismo namespace basta con usar `<servicio>`.

Por último, por defecto en Kubernetes todos los Pods se pueden conectar con todos, incluso entre namespaces distintos. Una **NetworkPolicy** te permite cambiar eso y decidir quién puede conectarse a qué. Ojo, que las NetworkPolicies las aplica el plugin de red del cluster, y no todos lo hacen. Desde kind v0.24 la red por defecto (kindnet) sí las aplica, así que no necesitas instalar nada más.

## Manos a la obra

**1. Un namespace para hoy**

Desde la raíz del repo, trae la carpeta de hoy con `git pull`. Si estás en Killercoda, clona el repo, porque en el paso 5 vamos a usar un archivo de esta carpeta:

```bash
git clone https://github.com/codeanding/adviento-containers.git
cd adviento-containers
```

Después crea el namespace de hoy:

```bash
k create ns dia10
k config set-context --current --namespace=dia10
```

- `k create ns dia10` crea un namespace llamado `dia10`. Así todo lo de hoy queda separado y al final es fácil de revisar.
- `k config set-context --current --namespace=dia10` cambia el namespace por defecto de tu sesión. Desde ahora, todos los comandos de `kubectl` usan `dia10` sin que tengas que escribir `-n dia10` cada vez. Es un truco muy usado en la CKA.

**2. La app y su Service**

```bash
k create deployment api --image=TU_USUARIO/adviento-app:v1 --replicas=2 --port=8080
k expose deploy api --port=80 --target-port=8080
k get svc api
k get endpointslices -l kubernetes.io/service-name=api
```

- `k create deployment api` crea un Deployment de 2 réplicas con tu imagen, igual que ayer.
- `k expose deploy api` crea un Service con el mismo nombre del Deployment y copia su selector (`app=api`). `--port=80` es el puerto del Service, y `--target-port=8080` es el puerto donde escucha la app dentro del Pod. Así, quien se conecte al Service por el 80 llega al 8080 de algún Pod.
- En la salida de `k get svc api` vas a ver el tipo `ClusterIP` y la IP virtual del Service.
- `k get endpointslices -l kubernetes.io/service-name=api` muestra el EndpointSlice del Service. Kubernetes le pone ese label para que sepas a qué Service pertenece, y en la columna `ENDPOINTS` aparecen las IPs de los 2 Pods. Si todavía dice `<unset>`, espera unos segundos a que los Pods estén listos y vuelve a correrlo.

Si tu imagen no corre en este cluster (`ErrImagePull`), usa la imagen de respaldo `ghcr.io/codeanding/adviento-app:v1`, igual que el día 9.

Ahora escala el Deployment a 3 réplicas y vuelve a mirar el EndpointSlice. La IP del Pod nuevo aparece sola, sin que toques el Service:

```bash
k scale deploy api --replicas=3
k get endpointslices -l kubernetes.io/service-name=api
```

**3. DNS**

Vamos a crear un Pod temporal para probar el DNS desde dentro del cluster:

```bash
k run tmp --rm -it --image=busybox:1.38 --restart=Never -- sh
```

- `-it` conecta tu terminal al contenedor, para que puedas escribir comandos adentro.
- `--rm` borra el Pod apenas salgas.
- `--restart=Never` crea un Pod simple, que no se reinicia cuando termina.
- Lo que va después de `--` es el comando que corre el contenedor, en este caso una shell (`sh`).

Cuando aparezca el prompt, ya estás dentro del Pod. Corre esto:

```sh
nslookup api.dia10.svc.cluster.local
wget -qO- http://api
cat /etc/resolv.conf     # mira la línea search: por eso funciona el nombre corto
exit
```

- `nslookup` consulta el DNS. En la salida vas a ver que el nombre completo del Service apunta a su IP virtual.
- `wget -qO- http://api` hace una petición HTTP al Service usando solo su nombre corto. `-q` oculta los mensajes de progreso y `-O-` muestra la respuesta en la terminal en vez de guardarla en un archivo.
- En `/etc/resolv.conf`, la línea `search` lista los sufijos que se prueban cuando un nombre no está completo (`dia10.svc.cluster.local`, `svc.cluster.local` y `cluster.local`). Por eso `api` se convierte en `api.dia10.svc.cluster.local`.

Ahora probemos lo mismo desde otro namespace, en este caso `default`:

```bash
k run tmp -n default --rm -it --image=busybox:1.38 --restart=Never -- sh -c 'wget -qO- -T 2 http://api; wget -qO- -T 2 http://api.dia10'
```

Esta vez el contenedor no abre una shell, sino que `sh -c` corre los dos comandos que van entre comillas. `-T 2` hace que `wget` deje de esperar a los 2 segundos.

En la salida vas a ver que el nombre corto falla con `bad address`, porque desde `default` el sufijo de búsqueda es `default.svc.cluster.local` y ahí no hay ningún Service `api`. En cambio, `api.dia10` sí funciona, porque se completa como `api.dia10.svc.cluster.local`.

**4. Un Service NodePort**

Ahora vamos a crear un segundo Service para la misma app, esta vez de tipo NodePort.

<!-- tabs -->
#### Codespaces o tu computador

```bash
k expose deploy api --name=api-np --type=NodePort --port=80 --target-port=8080
k get svc api-np          # mira el puerto 3xxxx
docker exec adviento-worker curl -s localhost:<NODEPORT>
```

Recuerda que en kind cada nodo es un contenedor, así que con `docker exec adviento-worker` corremos `curl` dentro del nodo `adviento-worker`. Reemplaza `<NODEPORT>` por el número que viste en la columna `PORT(S)`, después de `80:`.

#### Killercoda

Tu terminal ya está en un nodo, así que puedes correr el `curl` directamente, sin el `docker exec`:

```bash
k expose deploy api --name=api-np --type=NodePort --port=80 --target-port=8080
k get svc api-np          # mira el puerto 3xxxx
curl -s localhost:<NODEPORT>
```
<!-- /tabs -->

- `--name=api-np` le da otro nombre al Service, porque `api` ya existe.
- `--type=NodePort` cambia el tipo. Kubernetes elige un puerto libre entre 30000 y 32767 y lo abre en todos los nodos.
- `curl -s` hace la petición sin mostrar la barra de progreso. En la salida deberías ver la respuesta de la app. Si justo después de crear el Service la salida queda vacía, espera unos segundos y vuelve a intentarlo.

**5. Decide quién puede conectarse a la api**

Vamos a crear dos Pods de prueba, uno con el label `acceso=api` y otro sin él:

```bash
k run cliente --image=busybox:1.38 -l acceso=api -- sleep 1d
k run intruso --image=busybox:1.38 -- sleep 1d
k exec cliente -- wget -qO- -T 2 http://api
k exec intruso -- wget -qO- -T 2 http://api
```

- `-l acceso=api` le pone el label `acceso=api` al Pod `cliente`. El Pod `intruso` no lo tiene.
- `sleep 1d` deja el contenedor esperando un día, para que el Pod siga vivo y podamos correr comandos adentro.
- `k exec cliente -- wget ...` corre `wget` dentro del Pod `cliente`, como vimos el día 8.

Por ahora los dos llegan a la api, porque no hay ninguna NetworkPolicy. Abre el archivo [`solo-clientes.yaml`](solo-clientes.yaml) de esta carpeta:

- `podSelector` con `app: api` indica a qué Pods protege la política, en este caso a los Pods de la api.
- `policyTypes: [Ingress]` dice que la política controla el tráfico de entrada.
- En `ingress.from`, el `podSelector` con `acceso: api` indica quién puede entrar, y `ports` limita la entrada al puerto 8080 (el del Pod, no el del Service).

Apenas una política selecciona un Pod, todo el tráfico de entrada que la política no permite queda bloqueado. Aplícala y repite las pruebas:

```bash
k apply -f dias/10-services/solo-clientes.yaml
k exec cliente -- wget -qO- -T 2 http://api
k exec intruso -- wget -qO- -T 2 http://api     # download timed out
```

Ahora `cliente` sigue llegando, pero la petición de `intruso` termina con `download timed out`. La política no le responde con un error, simplemente descarta sus paquetes, y por eso `wget` espera hasta los 2 segundos del `-T 2`.

A diferencia de los Pods o los Deployments, no hay un comando imperativo para crear una NetworkPolicy. Para escribirlas puedes apoyarte en `k explain networkpolicy.spec.ingress` y en los ejemplos de la documentación.

> [!TIP]
> Prueba el NodePort del paso 4 unas cuantas veces más. Vas a ver que algunas peticiones responden y otras no. Esto pasa porque el tráfico entra por el nodo, no desde un Pod con `acceso=api`, así que la política lo bloquea. Pero Kubernetes siempre deja pasar el tráfico entre un nodo y sus propios Pods, para que funcionen las probes del kubelet. Por eso, cuando el NodePort te envía a un Pod que está en ese mismo nodo, sí responde.

**Verifica:**

```bash
codeanding verify 10
```

## Reto extra: default deny y abrir solo lo necesario

En producción lo habitual es partir con todo cerrado y abrir solo lo que se necesita. Vamos a hacer eso en el namespace `dia10`:

1. Crea una política `default-deny` que bloquee todo el tráfico de entrada y de salida de todos los Pods.
2. Comprueba que `cliente` ya ni siquiera puede resolver el nombre `api`, y piensa por qué.
3. Abre solo lo necesario para que:
   - Todos los Pods del namespace puedan resolver nombres con CoreDNS.
   - `cliente` llegue a la api.
   - `intruso` no llegue a la api.
   - `cliente` no pueda salir a internet (`wget -qO- -T 3 http://example.com` tiene que fallar).

Pistas:
- Si pones `Egress` en `policyTypes` y no agregas reglas, no sale nada. Eso incluye las consultas DNS al puerto 53, que usan UDP y también TCP.
- CoreDNS vive en `kube-system` con el label `k8s-app=kube-dns`, y todos los namespaces tienen el label `kubernetes.io/metadata.name` con su nombre.
- Si pones un `namespaceSelector` y un `podSelector` en el mismo elemento de `to`, se tienen que cumplir los dos (AND). Si van en elementos separados, basta con que se cumpla uno (OR).
- La política de salida ve el puerto del Pod (8080), no el del Service (80).

```bash
codeanding verify 10 --extra
```

## Al terminar

Hayas hecho el reto o no, vuelve al namespace `default`, porque en los próximos días vamos a crear todo ahí:

```bash
k config set-context --current --namespace=default
```

## Para seguir aprendiendo

- [Service](https://kubernetes.io/docs/concepts/services-networking/service/)
- [Network Policies](https://kubernetes.io/docs/concepts/services-networking/network-policies/)
