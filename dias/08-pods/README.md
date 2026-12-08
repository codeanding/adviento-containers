# Día 8: Pods y kubectl imperativo

Hoy vas a crear tus primeros Pods sin escribir YAML desde cero. Vamos a usar `kubectl run`, `--dry-run=client -o yaml` y `kubectl explain`, que es justo como se trabaja en el examen de la CKA.

## El concepto

Ayer vimos que Kubernetes corre Pods en los nodos, y hoy vas a crear los tuyos. Antes, veamos algunas ideas importantes:

- Un **Pod** es lo más pequeño que corre Kubernetes, y agrupa uno o más contenedores que corren juntos en el mismo nodo. Esos contenedores comparten la red (tienen la misma IP y se hablan por `localhost`) y pueden compartir volúmenes, que son carpetas montadas dentro de ellos.
- La mayoría de los Pods tiene un solo contenedor. Se usan varios cuando uno ayuda al otro, por ejemplo cuando un contenedor lee los logs de la app y los envía a otro lugar. A ese ayudante se le llama **sidecar**, y lo vas a armar en el reto extra de hoy.
- Durante su vida, un Pod pasa por distintas fases. Parte en `Pending` (mientras espera un nodo o descarga la imagen), luego pasa a `Running` y termina en `Succeeded` si sus contenedores terminaron bien, o en `Failed` si alguno falló.
- Los Pods son desechables. Si se borra uno o se cae su nodo, no vuelve por su cuenta. Por eso casi nunca vas a crear Pods sueltos, sino que los va a crear un Deployment (mañana) o un Job (el día 14), que se encargan de reemplazarlos. Aun así, todo lo demás se construye sobre ellos, así que vale la pena conocerlos bien.

Todo lo que existe en Kubernetes es un objeto que se puede escribir en YAML, y casi siempre tiene estas partes:

- `apiVersion` y `kind` indican qué tipo de objeto es, por ejemplo `v1` y `Pod`.
- `metadata` guarda su nombre y sus labels.
- `spec` describe lo que quieres, es decir, el estado deseado que vimos el día 7.
- `status` muestra lo que está pasando realmente. Este lo escribe Kubernetes, no tú.

Hay dos formas de crear objetos. La forma imperativa es cuando le dices a `kubectl` qué hacer con un comando (`k run`, `k create`). La declarativa es cuando le entregas un archivo YAML con lo que quieres (`k apply -f`).

En el trabajo y en el examen de la CKA se suelen mezclar las dos. Generas el YAML con un comando, lo editas y lo aplicas, y así no tienes que escribirlo desde cero ni pelear con la indentación.

Por último, `kubectl explain` es como tener la documentación de la API dentro de tu terminal. Te muestra qué campos tiene cada objeto y para qué sirve cada uno. Funciona sin internet, así que también lo puedes usar en el examen.

## Manos a la obra

Vamos a usar el cluster `adviento` del día 7 (en Killercoda, el que ya viene). Si lo borraste, puedes volver a crearlo con el comando del paso 1 del día 7.

**1. Un Pod en una línea**

```bash
k run web --image=nginx:1.30-alpine --labels=app=web
k get pod web -o wide
k describe pod web | tail -8     # los eventos: scheduled, pulling, started
k logs web
```

- `k run web` crea un Pod llamado `web`. Con `--image` eliges la imagen y con `--labels=app=web` le pones el label `app=web`, que vamos a usar mañana para encontrarlo.
- `-o wide` agrega la IP del Pod y el nodo donde quedó, que eligió el scheduler del día 7.
- `k describe` muestra todo lo que Kubernetes sabe del Pod. Con `tail -8` nos quedamos solo con el final, la sección `Events`. Ahí vas a ver que el scheduler lo asignó a un nodo (`Scheduled`), que el kubelet descargó la imagen (`Pulling` y `Pulled`) y que arrancó el contenedor (`Created` y `Started`). Cuando un Pod no arranca, casi siempre la explicación está en estos eventos.
- `k logs` muestra lo que el contenedor escribió en su salida, igual que `docker logs`.

Si en la salida de `get pod` todavía aparece `ContainerCreating`, espera unos segundos y vuelve a correrlo, porque aún está descargando la imagen.

**2. Genera el YAML, no lo escribas**

```bash
k run api --image=nginx:1.30-alpine --port=80 --env=DIA=8 --dry-run=client -o yaml > api.yaml
cat api.yaml
```

- `--port=80` declara el puerto en el que escucha el contenedor, y `--env=DIA=8` crea la variable de entorno `DIA` con el valor `8`.
- `--dry-run=client` no crea nada en el cluster, solo arma el objeto que enviaría. Con `-o yaml` lo imprime en YAML, y `> api.yaml` guarda esa salida en un archivo.

Si abres `api.yaml` vas a reconocer las partes que vimos en el concepto: `apiVersion`, `kind`, `metadata` con el nombre y un label `run: api` (que `k run` agrega por su cuenta), y `spec` con el contenedor. Los campos `resources: {}`, `dnsPolicy` y `status: {}` son valores vacíos o por defecto, así que puedes dejarlos tal cual.

Si quieres, prueba también `-o kyaml` en vez de `-o yaml`. Es un formato nuevo de `kubectl` que se parece a JSON, no depende de la indentación y no convierte `no` en `false`.

**3. Busca el campo con `explain`**

Ahora vamos a ponerle un límite de 64 MiB de memoria al contenedor `api`. Si la app intenta usar más que eso, el contenedor se detiene y en su estado aparece `OOMKilled`. Para encontrar dónde va ese campo, usamos `explain`:

```bash
k explain pod.spec.containers.resources
k explain pod.spec.containers.resources.limits
```

El camino `pod.spec.containers.resources` sigue la misma estructura del YAML, o sea, el campo `resources` de cada contenedor dentro de `spec`. En la salida vas a ver que `limits` es un mapa de recurso a cantidad, por ejemplo `memory: 64Mi`. `Mi` son mebibytes (1024 × 1024 bytes), y si escribes `64M` son megabytes, que es un poco menos.

Abre `api.yaml` con el editor que prefieras, reemplaza `resources: {}` por el límite y aplícalo. Ojo con la indentación, porque `resources` tiene que quedar a la misma altura que `image` y `name`.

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
- `k exec api` corre un comando dentro del contenedor del Pod. El `--` separa las opciones de `kubectl` del comando que quieres correr, que en este caso es `printenv DIA`. La salida debería ser `8`.

**4. Un Pod casi no se puede cambiar**

Cambia el valor de `DIA` en `api.yaml` a `"9"` y vuelve a aplicar el archivo:

```bash
k apply -f api.yaml
```

Vas a ver un error `Forbidden: pod updates may not change fields other than ...` con la lista de campos que sí se pueden cambiar. Al final aparecen las diferencias entre lo que hay y lo que pediste (con `-` lo que había y con `+` lo nuevo). Esto pasa porque en un Pod que ya existe solo se pueden cambiar la imagen y unos pocos campos más. Para cambiar el resto hay que recrearlo:

```bash
k replace --force -f api.yaml
```

`--force` borra el Pod y lo vuelve a crear con el archivo. En la práctica es otro Pod, con otra IP, y se pierde lo que tenía adentro. Por eso casi siempre se usan Deployments (los vemos mañana), que se encargan de reemplazar los Pods por ti.

Antes de seguir, vuelve a poner `DIA` en `"8"` en `api.yaml` y recrea el Pod con el mismo `k replace --force -f api.yaml`, porque la verificación revisa que quede en 8.

**5. Entra al Pod desde tu máquina**

```bash
k port-forward pod/web 8080:80
```

A la IP del Pod solo se puede llegar desde dentro del cluster. `port-forward` abre un túnel desde el puerto 8080 de tu máquina hasta el puerto 80 del Pod `web`, pasando por el API server, y se queda corriendo mientras el túnel esté abierto.

Abre otra terminal y corre `curl localhost:8080`. En la salida deberías ver la página de bienvenida de nginx. Cuando termines, vuelve a la primera terminal y cierra el túnel con `Ctrl+C`.

**Verifica:**

```bash
codeanding verify 8
```

## Reto extra: init container y sidecar nativo

Crea un Pod `con-sidecar` con `restartPolicy: Never` que tenga:

1. Un init container `preparar` que deje un archivo de config en un volumen compartido y termine.
2. Un sidecar `logs` que muestre en su salida lo que la app escribe en `/datos/app.log`.
3. Un contenedor principal `app` que lea la config, escriba 5 líneas en el log y termine.

El Pod tiene que llegar a `Succeeded` aunque el sidecar nunca termine por su cuenta, y `k logs con-sidecar -c logs` tiene que mostrar las 5 líneas.

Antes de empezar, te explico dos conceptos que vas a necesitar:
- Un **init container** corre antes que los contenedores principales, y tiene que terminar para que ellos arranquen. Se usa para preparar cosas, como descargar una config.
- Un volumen **`emptyDir`** es una carpeta vacía que se crea junto con el Pod y que pueden montar todos sus contenedores. Se borra cuando se borra el Pod.

Pistas:
- Desde la 1.33, un sidecar es un init container con `restartPolicy: Always`. Arranca antes que la app, pero no necesita terminar. Puedes buscar el campo con `k explain pod.spec.initContainers.restartPolicy`.
- Usa `busybox:1.38` y un volumen `emptyDir`.
- Prueba primero poniendo el sidecar en `containers` y fíjate por qué el Pod nunca termina.
- Cuando la app termina, Kubernetes le envía la señal `SIGTERM` al sidecar para que se detenga. Si el Pod tarda 30 segundos en pasar a `Succeeded`, es porque el sidecar ignoró esa señal y Kubernetes esperó el tiempo máximo antes de detenerlo a la fuerza. Revisa qué hace el PID 1 de un contenedor cuando recibe `SIGTERM` y busca `trap` en la ayuda de `sh`.

```bash
codeanding verify 8 --extra
```

## Para seguir aprendiendo

- [Pods](https://kubernetes.io/docs/concepts/workloads/pods/)
- [Sidecar Containers](https://kubernetes.io/docs/concepts/workloads/pods/sidecar-containers/)
