# Día 16: Volúmenes: PV, PVC y StorageClass

**Hoy:** pides disco sin saber de dónde sale, compruebas que los datos sobreviven al Pod y montas una imagen como volumen.

## El concepto

- El disco de un contenedor muere con él. Para que los datos duren, montas un volumen.
- **PersistentVolume (PV):** un disco real (EBS, un NFS, una carpeta del nodo). Lo crea alguien de infraestructura o un provisioner.
- **PersistentVolumeClaim (PVC):** el pedido de tu app: "quiero 100Mi, lectura y escritura". Kubernetes lo **enlaza** (Bound) a un PV.
- **StorageClass:** el "tipo" de disco. Con ella, el PV se crea solo cuando llega el PVC (aprovisionamiento dinámico).
  - `reclaimPolicy`: qué pasa con el disco al borrar el PVC (`Delete` o `Retain`).
  - `volumeBindingMode: WaitForFirstConsumer`: el disco se crea recién cuando un Pod lo usa, en el nodo de ese Pod.
  - `allowVolumeExpansion`: si se puede agrandar el PVC después.
- En `kind`, la StorageClass `standard` usa **local-path-provisioner**: una carpeta en el disco del nodo. Sirve para practicar, pero el tamaño **no es un límite real** y no se puede expandir.
- **Novedad (GA en 1.36):** los **image volumes** montan una imagen OCI como volumen de solo lectura. Sirven para separar datos (modelos de IA, configs, binarios) de la imagen de la app.

## Manos a la obra

```bash
k create ns dia16
k config set-context --current --namespace=dia16
cd dias/16-volumenes
```

**1. La StorageClass de kind**

```bash
k get sc
k get sc standard -o yaml | grep -E 'provisioner|reclaimPolicy|volumeBindingMode'
```

**2. Pide un disco**

```bash
k apply -f pvc.yaml
k get pvc datos    # Pending
```

`Pending` no es un error: con `WaitForFirstConsumer` espera a que un Pod lo use. Revisa [`escritor.yaml`](escritor.yaml) y aplícalo:

```bash
k apply -f escritor.yaml
k get pvc datos    # Bound
k get pv           # el PV se creó solo
k exec escritor -- cat /datos/visitas.log
```

**3. Los datos sobreviven al Pod**

```bash
k delete pod escritor
k apply -f escritor.yaml
k exec escritor -- cat /datos/visitas.log    # dos líneas
```

¿Dónde está el disco de verdad?

```bash
k get pv -o custom-columns='PV:.metadata.name,RUTA:.spec.hostPath.path,NODO:.spec.nodeAffinity.required.nodeSelectorTerms[0].matchExpressions[0].values[0]'
```

Es una carpeta en un nodo. Por eso el PV tiene `nodeAffinity`: el Pod que lo use tiene que caer en ese nodo.

**4. ¿Y si me quedo corto?**

```bash
k patch pvc datos -p '{"spec":{"resources":{"requests":{"storage":"1Gi"}}}}'
k explain storageclass.allowVolumeExpansion
```

`Forbidden`: la StorageClass no permite expandir. En la nube (por ejemplo, con el driver CSI de EBS) pones `allowVolumeExpansion: true` y el PVC crece en caliente. local-path no tiene ese driver: aunque crees una StorageClass con `allowVolumeExpansion: true`, el PVC queda esperando para siempre.

**5. Una imagen como volumen**

Revisa [`con-imagen.yaml`](con-imagen.yaml): monta tu imagen del día 5 en `/app` de un busybox. Cambia `TU_USUARIO` y aplícalo:

```bash
k apply -f con-imagen.yaml
k exec con-imagen -- ls -l /app/app        # el binario de tu app, sin correrla
k exec con-imagen -- touch /app/hola        # falla: es de solo lectura
```

**Verifica:**

```bash
codeanding verify 16
```

## Reto extra: rescata los datos

Borrar un PVC con `reclaimPolicy: Delete` borra el disco. Hoy lo evitas y rescatas los datos.

1. Crea un PVC `importante` (50Mi, StorageClass `standard`) y un Pod que escriba `no me borres` en `/datos/nota.txt`.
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
> Al terminar, vuelve al namespace `default`: `k config set-context --current --namespace=default`. El PV del reto tiene `Retain`, así que borrar el namespace no lo borra: `k delete pv <nombre>` cuando ya no lo necesites.

## Para seguir aprendiendo

- [Persistent Volumes](https://kubernetes.io/docs/concepts/storage/persistent-volumes/)
- [Image volumes](https://kubernetes.io/docs/tasks/configure-pod-container/image-volumes/)
