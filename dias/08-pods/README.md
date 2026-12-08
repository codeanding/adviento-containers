# Día 8: Pods y kubectl imperativo

**Hoy:** vas a crear Pods sin escribir YAML desde cero, como en la CKA, con `kubectl run`, `--dry-run=client -o yaml` y `kubectl explain`.

## El concepto

Ayer viste que Kubernetes corre **Pods** en los nodos. Hoy creas los tuyos.

- Un **Pod** es la unidad mínima de Kubernetes: uno o más contenedores que corren juntos en el mismo nodo. Comparten la red (tienen la misma IP y se hablan por `localhost`) y pueden compartir volúmenes, que son carpetas montadas en los contenedores.
- La mayoría de los Pods tiene un solo contenedor. Se usan varios cuando uno ayuda al otro, por ejemplo un contenedor que lee los logs de la app y los manda a otro lado. Ese ayudante se llama **sidecar** y es el reto extra de hoy.
- Un Pod pasa por **fases**: `Pending` (esperando nodo o bajando la imagen), `Running`, y al final `Succeeded` si sus contenedores terminaron bien o `Failed` si alguno falló.
- Un Pod es **desechable**. Si se borra o su nodo se cae, no vuelve solo. Por eso casi nunca creas Pods sueltos: los crea un Deployment (mañana) o un Job (el día 14), que se encargan de reemplazarlos. Pero todo lo demás se arma sobre ellos.

Todo lo que existe en Kubernetes es un **objeto** que se puede escribir en YAML, y casi siempre tiene estas partes:

- `apiVersion` y `kind`: qué tipo de objeto es, por ejemplo `v1` y `Pod`.
- `metadata`: su nombre y sus labels.
- `spec`: lo que quieres, el estado deseado del día 7.
- `status`: lo que está pasando de verdad. Lo escribe Kubernetes, no tú.

Hay dos formas de crear objetos:

- **Imperativo**: le dices a `kubectl` qué hacer con un comando (`k run`, `k create`).
- **Declarativo**: le das un archivo YAML con lo que quieres (`k apply -f`).

En el trabajo y en el examen de la CKA se mezclan: generas el YAML con un comando, lo editas y lo aplicas. Así no lo escribes desde cero ni te equivocas con la indentación.

`kubectl explain` es la documentación de la API dentro de tu terminal. Te dice qué campos tiene cada objeto y para qué sirven. Funciona sin internet, también en el examen.

## Manos a la obra

Usa el cluster `adviento` del día 7 (en Killercoda, el que ya viene). Si lo borraste, vuelve a crearlo con el comando del paso 1 del día 7.

**1. Un Pod en una línea**

```bash
k run web --image=nginx:1.30-alpine --labels=app=web
k get pod web -o wide
k describe pod web | tail -8     # los eventos: scheduled, pulling, started
k logs web
```

- `k run web` crea un Pod llamado `web`. `--image` dice qué imagen usar y `--labels=app=web` le pone el label `app=web`, que vas a usar mañana para encontrarlo.
- `-o wide` agrega la IP del Pod y el nodo donde cayó. Lo eligió el scheduler del día 7.
- `k describe` muestra todo lo que Kubernetes sabe del Pod. `tail -8` deja solo el final, la sección `Events`: el scheduler lo asignó a un nodo (`Scheduled`), el kubelet bajó la imagen (`Pulling` y `Pulled`) y arrancó el contenedor (`Created` y `Started`). Cuando un Pod no arranca, la respuesta casi siempre está en estos eventos.
- `k logs` muestra lo que el contenedor escribió en su salida, como `docker logs`.

Si `get pod` todavía dice `ContainerCreating`, espera unos segundos y vuelve a correrlo: está bajando la imagen.

**2. Genera el YAML, no lo escribas**

```bash
k run api --image=nginx:1.30-alpine --port=80 --env=DIA=8 --dry-run=client -o yaml > api.yaml
cat api.yaml
```

- `--port=80` declara el puerto en que escucha el contenedor y `--env=DIA=8` crea la variable de entorno `DIA` con el valor `8`.
- `--dry-run=client` no crea nada, solo arma el objeto que mandaría al cluster. Con `-o yaml` lo imprime en YAML, y `> api.yaml` guarda esa salida en un archivo.

En `api.yaml` reconoces las partes del concepto: `apiVersion`, `kind`, `metadata` con el nombre y un label `run: api` que `k run` pone solo, y `spec` con el contenedor. `resources: {}`, `dnsPolicy` y `status: {}` son valores vacíos o por defecto; puedes dejarlos.

Prueba también `-o kyaml` en vez de `-o yaml`. Es un formato nuevo de `kubectl` que se parece a JSON: no depende de la indentación y no convierte `no` en `false`.

**3. Busca el campo con `explain`**

Vas a ponerle un límite de 64 MiB de memoria al contenedor `api`: si la app intenta usar más, el contenedor se detiene y en su estado aparece `OOMKilled`. Para encontrar dónde va ese campo, usa `explain`:

```bash
k explain pod.spec.containers.resources
k explain pod.spec.containers.resources.limits
```

El camino `pod.spec.containers.resources` es el mismo que en el YAML: dentro de `spec`, en cada contenedor, el campo `resources`. La salida dice que `limits` es un mapa de recurso a cantidad, por ejemplo `memory: 64Mi`. `Mi` son mebibytes (1024 × 1024 bytes); si escribes `64M` son megabytes, un poco menos.

Edita `api.yaml` con el editor que prefieras, reemplaza `resources: {}` por el límite y aplícalo. Ojo con la indentación: `resources` va a la misma altura que `image` y `name`.

```yaml
    resources:
      limits:
        memory: 64Mi
```

```bash
k apply -f api.yaml
k exec api -- printenv DIA
```

- `k apply -f` crea el objeto que describe el archivo, o lo actualiza si ya existe.
- `k exec api` corre un comando dentro del contenedor del Pod. Lo que va después de `--` es el comando: `printenv DIA` imprime la variable, y tiene que salir `8`. El `--` separa las opciones de `kubectl` del comando que quieres correr.

**4. Un Pod casi no se puede cambiar**

Cambia el valor de `DIA` en `api.yaml` a `"9"` y vuelve a aplicar:

```bash
k apply -f api.yaml
```

La salida muestra un error `Forbidden: pod updates may not change fields other than ...` con la lista de campos que sí se pueden cambiar, y al final las diferencias entre lo que hay y lo que pediste (`-` lo que había, `+` lo nuevo). En un Pod que ya existe solo se pueden cambiar la imagen y unos pocos campos más. Para cambiar el resto, hay que recrearlo:

```bash
k replace --force -f api.yaml
```

`--force` borra el Pod y lo crea de nuevo con el archivo. Es otro Pod: cambia su IP y se pierde lo que tenía adentro. Por eso casi siempre se usan Deployments, que vemos mañana: se encargan de reemplazar los Pods por ti.

Ahora vuelve a poner `DIA` en `"8"` en `api.yaml` y recrea el Pod con el mismo `k replace --force -f api.yaml`. La verificación revisa que quede en 8.

**5. Entra al Pod desde tu máquina**

```bash
k port-forward pod/web 8080:80
```

La IP del Pod solo se alcanza desde dentro del cluster. `port-forward` abre un túnel desde el puerto 8080 de tu máquina hasta el puerto 80 del Pod `web`, pasando por el API server. El comando se queda corriendo mientras el túnel está abierto.

Abre otra terminal y corre `curl localhost:8080`. Tiene que salir la página de bienvenida de nginx. Vuelve a la primera terminal y corta el túnel con `Ctrl+C`.

**Verifica:**

```bash
codeanding verify 8
```

## Reto extra: init container y sidecar nativo

Crea un Pod `con-sidecar` con `restartPolicy: Never` que tenga:

1. Un **init container** `preparar` que deje un archivo de config en un volumen compartido y termine.
2. Un **sidecar** `logs` que muestre en su salida lo que la app escribe en `/datos/app.log`.
3. Un contenedor principal `app` que lea la config, escriba 5 líneas en el log y **termine**.

El Pod tiene que llegar a **`Succeeded`** aunque el sidecar nunca termine por su cuenta, y `k logs con-sidecar -c logs` tiene que mostrar las 5 líneas.

Antes, dos conceptos:
- Un **init container** corre antes que los contenedores principales y tiene que terminar para que ellos arranquen. Sirve para preparar cosas, como bajar una config.
- Un volumen **`emptyDir`** es una carpeta vacía que se crea con el Pod y que pueden montar todos sus contenedores. Se borra cuando el Pod se borra.

Pistas:
- Desde la 1.33, un sidecar es un init container con `restartPolicy: Always`: arranca antes que la app, pero no tiene que terminar. Busca el campo con `k explain pod.spec.initContainers.restartPolicy`.
- Usa `busybox:1.38` y un volumen `emptyDir`.
- Prueba primero poniendo el sidecar en `containers` y fíjate por qué el Pod nunca termina.
- Cuando la app termina, Kubernetes le manda la señal `SIGTERM` al sidecar para que se detenga. Si tarda 30 segundos en pasar a `Succeeded`, es porque el sidecar ignoró esa señal y Kubernetes esperó el máximo antes de detenerlo a la fuerza. Revisa qué hace el PID 1 de un contenedor con `SIGTERM` y busca `trap` en la ayuda de `sh`.

```bash
codeanding verify 8 --extra
```

## Para seguir aprendiendo

- [Pods](https://kubernetes.io/docs/concepts/workloads/pods/)
- [Sidecar Containers](https://kubernetes.io/docs/concepts/workloads/pods/sidecar-containers/)
