# Día 1: Qué es un contenedor

**Hoy:** vas a ver que un contenedor es un proceso normal de Linux con dos cosas encima: namespaces y cgroups.

## El concepto

Cuando abres un programa en Linux, el sistema operativo crea un **proceso**. Cada proceso tiene un número, el **PID**, y en principio puede ver todo el computador: los demás procesos, los archivos y la red.

La parte del sistema operativo que maneja los procesos, la memoria y la CPU se llama **kernel**.

Un **contenedor** también es un proceso. La diferencia es que el kernel le pone dos tipos de barreras:

- Los **namespaces** limitan lo que el proceso puede ver. Con su propio namespace de PID, el proceso ve solo los procesos del contenedor y cree que es el número 1. Con su propio namespace de red tiene su propia IP, y con uno de archivos ve solo los archivos que trae la imagen. Hay varios tipos más, y cada uno aísla una cosa distinta.
- Los **cgroups** (control groups) limitan cuánto puede usar el proceso, por ejemplo cuánta memoria o cuánta CPU. Si se pasa del límite de memoria, el kernel lo mata. Hoy se usa la versión 2, **cgroups v2**, y Kubernetes ya no funciona con la versión 1.

Docker no inventa este aislamiento. Le pide al kernel que cree los namespaces y el cgroup, y después arranca tu proceso adentro.

**¿Y una máquina virtual?** Una VM simula un computador completo y corre adentro su propio sistema operativo, con su propio kernel. Un contenedor no trae kernel y usa el del computador donde corre, que se llama **host**. Por eso un contenedor arranca en milisegundos y una VM tarda minutos.

Hoy vas a comprobar todo esto con Docker. El proceso de ejemplo es nginx, un servidor web.

## Manos a la obra

**1. Un contenedor con límites**

```bash
docker run -d --name web --memory 64m --cpus 0.5 nginx:1.30-alpine
docker ps
```

Qué hace cada parte del primer comando:

- `docker run` crea un contenedor a partir de una imagen y lo arranca.
- `-d` lo deja corriendo en segundo plano, así recuperas la terminal.
- `--name web` le pone un nombre para usarlo en los pasos siguientes. Si no se lo pones, Docker inventa uno.
- `--memory 64m` le da un máximo de 64 MB de memoria, y `--cpus 0.5` medio núcleo de CPU. Docker guarda estos límites en un cgroup.
- `nginx:1.30-alpine` es la imagen: nginx 1.30 sobre Alpine, una distribución de Linux muy liviana. La primera vez, Docker la descarga.

`docker ps` lista los contenedores que están corriendo. Tiene que aparecer `web`.

Si repites el día y la salida dice que el nombre ya está en uso, borra el anterior con `docker rm -f web` y vuelve a crearlo.

**2. Lo que ve el contenedor vs. lo que ve el host**

`docker exec web <comando>` corre un comando dentro del contenedor `web`, que ya está andando. `ps` lista los procesos.

```bash
docker exec web ps     # adentro, nginx es el PID 1
docker top web         # afuera, el mismo proceso tiene otro PID
```

Adentro, nginx aparece como el PID 1, el primer proceso del sistema. `docker top` muestra los procesos del contenedor como los ve el host, y ahí el mismo nginx tiene un número mucho más grande. Es el mismo proceso. El namespace de PID solo cambia el número que el proceso ve desde adentro.

```bash
docker exec web ls /proc/1/ns    # los namespaces del proceso
docker exec web hostname         # su propio hostname (namespace UTS)
```

En Linux, la carpeta `/proc` tiene información de cada proceso. En `/proc/1/ns` hay un archivo por cada namespace del proceso 1, por ejemplo `pid`, `net` (red), `mnt` (archivos) y `uts` (nombre del equipo). El `hostname` que muestra el contenedor no es el de tu computador: Docker le asigna como nombre el comienzo del ID del contenedor, gracias al namespace UTS.

**3. Los límites son cgroups**

El kernel muestra los cgroups como archivos dentro de `/sys/fs/cgroup`. Desde adentro del contenedor solo ves los de su propio cgroup.

```bash
docker exec web cat /sys/fs/cgroup/memory.max   # 67108864 = 64 MB
docker exec web cat /sys/fs/cgroup/cpu.max      # 50000 100000 = medio CPU
docker exec web mount | grep cgroup             # cgroup2: es v2
```

- `memory.max` está en bytes: 64 × 1024 × 1024 = 67108864. Es el `--memory 64m` del paso 1.
- `cpu.max` dice que el proceso puede usar 50000 microsegundos de CPU por cada 100000. O sea, la mitad del tiempo de un núcleo, que es el `--cpus 0.5`.
- `mount` lista lo que está montado en el contenedor. Si la línea de cgroup dice `cgroup2`, estás en cgroups v2.

**4. Pasarse del límite de memoria**

Ahora un contenedor que usa más memoria de la que tiene permitida:

```bash
docker run --name goloso --memory 32m alpine:3.24 sh -c 'tail /dev/zero'
echo $?                                          # 137
docker inspect -f '{{.State.OOMKilled}}' goloso  # true
```

- Esta vez el `docker run` va sin `-d`, así que la terminal espera a que el contenedor termine.
- `sh -c '...'` corre el comando entre comillas dentro de una shell del contenedor.
- `/dev/zero` es un archivo especial que nunca se acaba. `tail` busca las últimas líneas de un archivo, y como este no tiene saltos de línea, guarda todo en memoria hasta que el kernel lo mata por pasarse de los 32 MB.
- `echo $?` muestra el código de salida del comando anterior. 137 es 128 + 9, y 9 es la señal `SIGKILL`, la que usa el kernel para matar el proceso sin aviso.
- `docker inspect` muestra los datos de un contenedor, y `-f` elige uno. `OOMKilled` significa que lo mataron por falta de memoria (Out Of Memory). Lo vas a ver de nuevo en Kubernetes.

En Killercoda, `OOMKilled` puede salir `false` aunque el kernel lo haya matado, porque su Docker no siempre lo registra, así que fíjate en el 137. Si repites este paso, primero borra el anterior con `docker rm -f goloso`.

**5. El kernel es compartido**

`uname -r` muestra la versión del kernel. Compara la del host con la del contenedor:

```bash
uname -r
docker exec web uname -r
```

En Codespaces o Linux salen iguales, porque el contenedor usa el kernel del host. En macOS o Windows no: Docker Desktop corre una VM con Linux y tus contenedores usan el kernel de *esa* VM.

**Verifica:**

```bash
codeanding verify 1
```

Cuando pase, puedes borrar los dos contenedores con `docker rm -f web goloso`.

## Reto extra: un "contenedor" sin Docker

Arma a mano lo que hace Docker, con `unshare` y cgroups v2. Necesitas Linux con `sudo`, así que hazlo en Codespaces o en Killercoda. En macOS o Windows no se puede, porque Docker corre dentro de una máquina virtual y los cgroups quedan adentro de ella. Si tu computador es macOS o Windows, abre un Codespace o Killercoda solo para el extra y conecta ahí el CLI con `codeanding login`.

1. Inicia un proceso con sus propios namespaces de PID y hostname. Adentro, `ps` tiene que mostrar solo un par de procesos y la salida de `echo $$` tiene que ser `1`.
2. Crea el cgroup `/sys/fs/cgroup/adviento` con un límite de memoria de **50 MB**.
3. Mete un proceso en ese cgroup y haz que se pase del límite.

Pistas: `unshare` corre un comando dentro de namespaces nuevos. En `man unshare` mira `--pid`, `--fork`, `--mount-proc` y `--uts`. Para el cgroup, usa los archivos `memory.max` y `cgroup.procs`. Si el sistema tiene swap, el proceso puede pasarse a disco en lugar de morir: pon también `0` en `memory.swap.max`.

```bash
codeanding verify 1 --extra
```

## Para seguir aprendiendo

- [Control Group v2 (kernel.org)](https://docs.kernel.org/admin-guide/cgroup-v2.html)
- [Kubernetes y cgroups v2](https://kubernetes.io/docs/concepts/architecture/cgroups/)
