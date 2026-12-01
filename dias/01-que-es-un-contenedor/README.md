# Día 1: Qué es un contenedor

**Hoy:** vas a ver que un contenedor es un proceso normal de Linux con dos cosas encima: namespaces y cgroups.

## El concepto

- **Namespaces** deciden qué ve el proceso: sus propios PIDs, su hostname, su red, sus archivos.
- **cgroups** deciden cuánto puede usar: memoria, CPU, procesos. Hoy todo usa **cgroups v2**; Kubernetes ya no corre en v1.
- **Una VM** trae su propio kernel. **Un contenedor** usa el kernel del host. Por eso arranca en milisegundos y no en minutos.

## Manos a la obra

**1. Un contenedor con límites**

```bash
docker run -d --name web --memory 64m --cpus 0.5 nginx:1.30-alpine
```

Si repites el día y la salida muestra que el nombre ya está en uso, borra el anterior con `docker rm -f web` y vuelve a crearlo.

**2. Lo que ve el contenedor vs. lo que ve el host**

```bash
docker exec web ps     # adentro, nginx es el PID 1
docker top web         # afuera, el mismo proceso tiene otro PID
```

Es el mismo proceso. El namespace de PID solo cambia el número que el proceso ve desde adentro.

```bash
docker exec web ls /proc/1/ns    # los namespaces del proceso
docker exec web hostname         # su propio hostname (namespace UTS)
```

**3. Los límites son cgroups**

```bash
docker exec web cat /sys/fs/cgroup/memory.max   # 67108864 = 64 MB
docker exec web cat /sys/fs/cgroup/cpu.max      # 50000 100000 = medio CPU
docker exec web mount | grep cgroup             # cgroup2: es v2
```

**4. Pasarse del límite de memoria**

```bash
docker run --name goloso --memory 32m alpine:3.24 sh -c 'tail /dev/zero'
echo $?                                          # 137
docker inspect -f '{{.State.OOMKilled}}' goloso  # true
```

`tail /dev/zero` usa memoria hasta que el kernel lo mata. El 137 es 128 + 9 (`SIGKILL`), y lo vas a ver de nuevo como `OOMKilled` en Kubernetes.

En Killercoda, `OOMKilled` puede salir `false` aunque el kernel lo haya matado, porque su Docker no siempre lo registra, así que fíjate en el 137. Si repites este paso, primero borra el anterior con `docker rm -f goloso`.

**5. El kernel es compartido**

```bash
uname -r
docker exec web uname -r
```

En Codespaces o Linux salen iguales. En macOS o Windows no: Docker Desktop corre una VM con Linux y tus contenedores usan *ese* kernel.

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

Pistas: `man unshare` (mira `--pid`, `--fork`, `--mount-proc`, `--uts`), y los archivos `memory.max` y `cgroup.procs`. Si el sistema tiene swap, el proceso puede pasarse a disco en lugar de morir: pon también `0` en `memory.swap.max`.

```bash
codeanding verify 1 --extra
```

## Para seguir aprendiendo

- [Control Group v2 (kernel.org)](https://docs.kernel.org/admin-guide/cgroup-v2.html)
- [Kubernetes y cgroups v2](https://kubernetes.io/docs/concepts/architecture/cgroups/)
