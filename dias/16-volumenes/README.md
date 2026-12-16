# Día 16: Volúmenes: PV, PVC y StorageClass

Hoy vas a pedir un disco sin saber de dónde sale, vas a comprobar que los datos sobreviven al Pod y vamos a montar una imagen como si fuera un volumen.

## El concepto

Todo lo que un contenedor escribe en su propio sistema de archivos se pierde cuando el contenedor muere. Para que los datos duren más que el Pod, hay que guardarlos en un **volumen**, y Kubernetes separa ese tema en tres piezas.

Un **PersistentVolume (PV)** es un disco real. Puede ser un disco EBS en AWS, una carpeta compartida por NFS o una carpeta en el disco de un nodo. Lo crea alguien de infraestructura o, más a menudo, un programa llamado *provisioner* que los crea a pedido.

Un **PersistentVolumeClaim (PVC)** es el pedido de tu app, algo como "necesito 100Mi donde pueda leer y escribir". Tu app nunca habla directo con el PV, sino que pide un PVC, y Kubernetes lo **enlaza** con un PV que cumpla. Cuando eso pasa, el PVC queda en estado `Bound`.

Una **StorageClass** es el tipo de disco. Con ella, el PV no tiene que existir antes, porque el provisioner lo crea solo cuando llega el PVC. A eso se le llama aprovisionamiento dinámico. Una StorageClass tiene tres campos importantes:

- `reclaimPolicy` dice qué pasa con el disco cuando borras el PVC. Con `Delete` se borra, y con `Retain` se queda.
- `volumeBindingMode: WaitForFirstConsumer` hace que el disco se cree recién cuando un Pod lo usa, y en el mismo nodo de ese Pod.
- `allowVolumeExpansion` dice si después se puede agrandar el PVC.

En `kind`, la StorageClass se llama `standard` y usa **local-path-provisioner**, que crea cada disco como una carpeta en el nodo. Sirve para practicar, pero el tamaño que pides **no es un límite real** y no se puede agrandar.

Por último, una novedad que pasó a estable en Kubernetes 1.36: los **image volumes**. Te permiten montar una imagen OCI como un volumen de solo lectura. Sirven para separar los datos de la imagen de la app, por ejemplo un modelo de IA, archivos de configuración o binarios.

## Manos a la obra

Hoy usamos los archivos de la carpeta `dias/16-volumenes` del repo.

> [!NOTE]
> En Killercoda no tienes el repo, así que primero clónalo con `git clone https://github.com/codeanding/adviento-containers` y entra a la carpeta `adviento-containers`. Además, ahí la StorageClass se llama `local-path` en vez de `standard`, así que usa ese nombre en los comandos de hoy.

```bash
k create ns dia16
k config set-context --current --namespace=dia16
cd dias/16-volumenes
```

**1. Conoce la StorageClass de kind**

```bash
k get sc
k get sc standard -o yaml | grep -E 'provisioner|reclaimPolicy|volumeBindingMode'
```

- `k get sc` lista las StorageClasses. La que dice `(default)` es la que usa un PVC que no pide ninguna en particular.
- El segundo comando muestra el YAML completo, y `grep -E` filtra solo las líneas que contienen alguna de esas tres palabras. Vas a ver el provisioner `rancher.io/local-path`, la política `Delete` y el modo `WaitForFirstConsumer`.

**2. Pide un disco**

Revisa [`pvc.yaml`](pvc.yaml). Es un PVC llamado `datos` que pide 100Mi con `ReadWriteOnce`, es decir, lectura y escritura desde un solo nodo a la vez. No dice qué StorageClass usar, así que usa la que está por defecto.

```bash
k apply -f pvc.yaml
k get pvc datos    # Pending
```

`Pending` no es un error. Con `WaitForFirstConsumer`, el PVC espera a que un Pod lo use. Revisa [`escritor.yaml`](escritor.yaml): es un Pod que monta el PVC en `/datos` y, cada vez que arranca, agrega la fecha al final de `/datos/visitas.log`. Aplícalo:

```bash
k apply -f escritor.yaml
k get pvc datos    # Bound
k get pv           # el PV se creó solo
k exec escritor -- cat /datos/visitas.log
```

Ahora el PVC está `Bound`, y `k get pv` muestra un PV que nadie creó a mano, porque lo creó el provisioner. El archivo tiene una línea con la fecha.

**3. Comprueba que los datos sobreviven al Pod**

```bash
k delete pod escritor
k apply -f escritor.yaml
k exec escritor -- cat /datos/visitas.log    # dos líneas
```

Borraste el Pod y creaste otro, pero el archivo ahora tiene dos líneas. El disco sobrevivió porque pertenece al PVC, no al Pod.

¿Dónde está el disco de verdad?

```bash
k get pv -o custom-columns='PV:.metadata.name,RUTA:.spec.hostPath.path,NODO:.spec.nodeAffinity.required.nodeSelectorTerms[0].matchExpressions[0].values[0]'
```

Este comando arma una tabla con el nombre del PV, la ruta en el nodo y el nombre del nodo. Vas a ver que el disco es una carpeta de uno de los nodos, en `/var/local-path-provisioner/` si usas kind o en `/opt/local-path-provisioner/` si estás en Killercoda. Por eso el PV tiene `nodeAffinity`: como los datos solo existen en ese nodo, cualquier Pod que use el PV tiene que caer ahí.

**4. ¿Y si te quedas corto de espacio?**

```bash
k patch pvc datos -p '{"spec":{"resources":{"requests":{"storage":"1Gi"}}}}'
k explain storageclass.allowVolumeExpansion
```

La salida del primer comando es `Forbidden`, porque la StorageClass no permite agrandar los discos. En la nube, por ejemplo con el driver CSI de EBS, se pone `allowVolumeExpansion: true` y el PVC crece sin detener el Pod. local-path no tiene un driver que sepa hacerlo, así que aunque crees una StorageClass con `allowVolumeExpansion: true`, el PVC se queda esperando para siempre.

**5. Monta una imagen como volumen**

Revisa [`con-imagen.yaml`](con-imagen.yaml). Es un Pod con busybox que monta tu imagen del día 5 en `/app`, en un volumen de tipo `image`. Cambia `TU_USUARIO` por tu usuario de Docker Hub, o usa la imagen de respaldo `ghcr.io/codeanding/adviento-app:v1`, y aplícalo:

```bash
k apply -f con-imagen.yaml
k exec con-imagen -- ls -l /app/app        # el binario de tu app, sin correrla
k exec con-imagen -- touch /app/hola        # falla: es de solo lectura
```

- `ls -l /app/app` muestra el binario de tu app dentro del contenedor de busybox. La app no está corriendo, solo sus archivos están disponibles.
- `touch /app/hola` intenta crear un archivo, y la salida es `Read-only file system`, porque un volumen de imagen siempre es de solo lectura.

**Verifica:**

```bash
codeanding verify 16
```

## Reto extra: rescata los datos

Si borras un PVC cuya política es `Delete`, también se borra el disco. Hoy vas a evitarlo y a rescatar los datos.

1. Crea un PVC `importante` de 50Mi, con la StorageClass `standard` (o `local-path` en Killercoda), y un Pod que escriba `no me borres` en `/datos/nota.txt`.
2. Haz que el PV de `importante` **no se borre** cuando borres el PVC.
3. Borra el Pod y el PVC `importante`. El PV tiene que seguir ahí, en estado `Released`.
4. Crea un PVC nuevo, `rescate`, que se enlace a **ese mismo PV**, y un Pod `lector` que lo monte en `/datos`.
5. `k exec lector -- cat /datos/nota.txt` muestra `no me borres`.

Pistas:
- La política está en el PV, no en la StorageClass: `k explain pv.spec.persistentVolumeReclaimPolicy`.
- Un PV `Released` no acepta un PVC nuevo. Mira qué guarda en `spec.claimRef`.
- `k explain pvc.spec.volumeName`.

```bash
codeanding verify 16 --extra
```

> [!WARNING]
> Al terminar, vuelve al namespace `default`: `k config set-context --current --namespace=default`. El PV del reto tiene `Retain`, así que borrar el namespace no lo borra. Cuando ya no lo necesites, bórralo con `k delete pv <nombre>`.

## Para seguir aprendiendo

- [Persistent Volumes](https://kubernetes.io/docs/concepts/storage/persistent-volumes/)
- [Image volumes](https://kubernetes.io/docs/tasks/configure-pod-container/image-volumes/)
