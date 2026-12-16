# Día 14: Más allá del Deployment: DaemonSet, Job y CronJob

Hoy vamos a correr un Pod en cada nodo, una tarea que termina y otra que se repite sola.

## El concepto

Un **Deployment** mantiene una cantidad de réplicas vivas para siempre, y si una se cae, crea otra. Eso es justo lo que quieres para una app web, pero no sirve para todo. Kubernetes tiene otros controladores para otros tipos de trabajo.

Un **DaemonSet** corre **un Pod en cada nodo**. No le dices cuántas réplicas quieres, porque la cantidad depende de los nodos: si agregas un nodo, aparece un Pod nuevo en él. Así se despliegan los agentes que tienen que estar en todas las máquinas, como los que recolectan logs o métricas. El propio `kube-proxy` es un DaemonSet.

Un **Job** corre Pods **hasta que terminan bien**, y ahí se detiene. Sirve para tareas que tienen un final, como una migración o un procesamiento de archivos. Con `completions` le dices cuántas veces tiene que terminar bien, y con `parallelism` cuántos Pods pueden correr a la vez. Si un Pod falla, el Job lo reintenta hasta llegar a `backoffLimit`.

Un **CronJob** crea un Job según un horario en formato cron, igual que el `cron` de Linux. Con el campo `timeZone` le indicas en qué zona horaria leer ese horario. Sin él, depende de la zona del control plane, que normalmente es UTC.

Un dato para la CKA: existen `k create job` y `k create cronjob`, pero no hay `k create daemonset`. El truco es generar un Deployment con `--dry-run` y transformarlo, que es justo lo que vamos a hacer.

## Manos a la obra

Usa el cluster `adviento` del día 7, que tiene 3 nodos. Hoy vamos a trabajar en un namespace propio:

```bash
k create ns dia14
k config set-context --current --namespace=dia14
```

`set-context --current --namespace=dia14` cambia el namespace por defecto de tu contexto actual. Desde ahora, todos los comandos van a `dia14` sin que tengas que escribir `-n dia14`.

**1. Crea un DaemonSet a partir de un Deployment**

```bash
k create deploy node-logger --image=busybox:1.38 --dry-run=client -o yaml \
  -- sh -c 'while true; do date; sleep 60; done' > ds.yaml
```

- Todo lo que va después de `--` es el comando del contenedor. Aquí es un `sh` que imprime la fecha cada 60 segundos, para que el Pod siga corriendo.
- La `\` al final de la primera línea solo indica que el comando sigue en la línea de abajo.

Abre `ds.yaml` y haz tres cambios: reemplaza `kind: Deployment` por `kind: DaemonSet` y borra las líneas `replicas`, `strategy` y `status`. Un DaemonSet no tiene esos campos, y si los dejas, `k apply` te va a mostrar un error. Después aplícalo:

```bash
k apply -f ds.yaml
k get ds node-logger
k get pods -o wide
```

`-o wide` agrega columnas a la salida, entre ellas `NODE`, que muestra en qué nodo quedó cada Pod. Vas a ver que tienes 3 nodos pero solo 2 Pods. ¿Por qué?

```bash
k describe node adviento-control-plane | grep Taints
```

La salida es `node-role.kubernetes.io/control-plane:NoSchedule`. El control plane tiene un **taint**, una marca que aleja a los Pods para que ese nodo quede reservado para los componentes de Kubernetes. Mañana lo vemos en detalle. Por ahora, para que el DaemonSet también corra ahí, el Pod necesita una **toleration**, que es su permiso para ignorar ese taint. Agrega esto en `spec.template.spec` de `ds.yaml`, al mismo nivel que `containers`:

```yaml
      tolerations:
      - key: node-role.kubernetes.io/control-plane
        operator: Exists
        effect: NoSchedule
```

`operator: Exists` significa que tolera el taint con esa clave, sin importar su valor.

> [!NOTE]
> Si estás en Killercoda, el cluster tiene 2 nodos y al control plane ya le quitaron el taint, así que vas a ver 2 de 2 Pods desde el principio. Agrega la toleration igual, porque la verificación la revisa y porque en un cluster real sí la vas a necesitar.

```bash
k apply -f ds.yaml
k get ds node-logger    # DESIRED 3
k get ds -n kube-system # kube-proxy y kindnet también son DaemonSets
```

Ahora la columna `DESIRED` dice 3, uno por nodo. El último comando muestra que el propio cluster usa DaemonSets para `kube-proxy` y para `kindnet`, la red de kind.

> [!NOTE]
> Este cambio tarda unos 30 segundos por Pod. Cuando Kubernetes detiene un contenedor, primero le envía una señal (`SIGTERM`) para que termine ordenadamente. Pero aquí `sh` es el proceso principal y la ignora, así que Kubernetes espera el plazo completo de `terminationGracePeriodSeconds` (30 segundos) antes de forzarlo.

**2. Reparte trabajo con un Job**

```bash
k create job contar --image=busybox:1.38 --dry-run=client -o yaml \
  -- sh -c 'echo "tarea $JOB_COMPLETION_INDEX en $(hostname)"; sleep 3' > job.yaml
k explain job.spec.completionMode
```

- El comando del contenedor imprime su número de tarea y el nombre del Pod, y espera 3 segundos.
- `k explain job.spec.completionMode` muestra la documentación de ese campo desde el propio cluster. Vas a ver que acepta `NonIndexed` (el valor por defecto) e `Indexed`.

En `job.yaml`, agrega esto dentro de `spec`, al mismo nivel que `template`:

```yaml
  completions: 5
  parallelism: 2
  completionMode: Indexed
  backoffLimit: 2
```

Con esto, el Job tiene que terminar bien 5 veces, con un máximo de 2 Pods a la vez, cada Pod con su número, y se rinde después de 2 reintentos fallidos.

> [!IMPORTANT]
> Si aplicaste `job.yaml` antes de agregar estos campos, `k apply` te va a responder `field is immutable`, porque la mayoría de los campos de un Job no se pueden cambiar después de crearlo. Bórralo con `k delete job contar` y vuelve a aplicarlo.

```bash
k apply -f job.yaml
k get pods -l job-name=contar -w      # de a 2. Sal con Ctrl+C
k get job contar                      # COMPLETIONS 5/5
k logs -l job-name=contar --prefix
```

- Kubernetes le pone el label `job-name=contar` a cada Pod del Job, y `-l` filtra por ese label.
- `-w` (de *watch*) deja el comando abierto y muestra cada cambio a medida que pasa. Vas a ver los Pods aparecer de a 2 y pasar a `Completed`.
- `k logs -l job-name=contar --prefix` muestra los logs de todos los Pods del Job, y `--prefix` agrega al inicio de cada línea el nombre del Pod que la escribió.

Con `Indexed`, cada Pod recibe su número, del 0 al 4, en la variable `JOB_COMPLETION_INDEX`. Así cada uno puede procesar su parte del trabajo, como un archivo distinto o un rango de IDs.

**3. Programa un CronJob con zona horaria**

```bash
k create cronjob reporte --image=busybox:1.38 --schedule="*/1 * * * *" -- date
k patch cronjob reporte -p '{"spec":{"timeZone":"America/Lima","successfulJobsHistoryLimit":2}}'
```

- `--schedule="*/1 * * * *"` es el horario en formato cron. Los cinco campos son minuto, hora, día del mes, mes y día de la semana, y `*/1` en el primero significa "cada minuto".
- `k patch` agrega dos campos. `timeZone` fija la zona horaria, y `successfulJobsHistoryLimit: 2` le dice al CronJob que guarde solo los 2 últimos Jobs exitosos y borre los anteriores.

Usa tu zona, por ejemplo `America/Mexico_City`, `America/Bogota` o `Europe/Madrid`. Prueba también una que no existe, como `America/Narnia`. La salida es `unknown time zone America/Narnia`, porque Kubernetes valida la zona antes de guardar el cambio.

No hace falta esperar al minuto siguiente para ver si funciona. Puedes lanzarlo a mano:

```bash
k create job reporte-manual --from=cronjob/reporte
k logs job/reporte-manual
k get jobs -w     # cada minuto aparece uno nuevo. Sal con Ctrl+C
```

- `--from=cronjob/reporte` crea un Job copiando la plantilla del CronJob, sin esperar su horario.
- `k logs job/reporte-manual` muestra la salida de `date`. La hora va a salir en UTC, porque `timeZone` solo cambia cuándo se lanza el Job, no la hora del contenedor.

**Verifica:**

```bash
codeanding verify 14
```

## Reto extra: un StatefulSet con Service headless

Un Deployment trata a sus Pods como intercambiables: les pone nombres al azar y ninguno tiene un disco propio. Una base de datos necesita lo contrario, que cada réplica tenga un nombre fijo y sus propios datos.

Crea en `dia14` un StatefulSet `db` con 3 réplicas (imagen `busybox:1.38`) que cumpla lo siguiente:

1. Los Pods se llaman `db-0`, `db-1` y `db-2`.
2. Cada uno tiene **su propio PVC** de 100Mi.
3. Al arrancar, cada Pod escribe su nombre en `/data/quien`, **solo si el archivo no existe**.
4. Un Service **headless** `db` hace que `db-1.db.dia14.svc.cluster.local` resuelva a la IP de `db-1`.
5. Si borras `db-1`, el Pod nuevo se llama igual, vuelve a montar el mismo disco y `/data/quien` sigue diciendo `db-1`.

Pistas:
- `k explain statefulset.spec.volumeClaimTemplates` y `k explain statefulset.spec.serviceName`.
- Un Service headless es un Service con `clusterIP: None`.
- El `nslookup` de busybox no usa los dominios de búsqueda, así que prueba con el nombre completo.

```bash
codeanding verify 14 --extra
```

> [!TIP]
> Al terminar, vuelve al namespace `default`: `k config set-context --current --namespace=default`.

## Para seguir aprendiendo

- [Jobs](https://kubernetes.io/docs/concepts/workloads/controllers/job/)
- [StatefulSets](https://kubernetes.io/docs/concepts/workloads/controllers/statefulset/)
