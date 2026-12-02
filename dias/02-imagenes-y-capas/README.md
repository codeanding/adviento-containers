# Día 2: Imágenes y capas

**Hoy:** vas a abrir una imagen por dentro y ver quién corre tus contenedores de verdad.

## El concepto

Ayer viste que un contenedor es un proceso aislado. Ese proceso necesita archivos para funcionar: el programa, sus librerías y carpetas como `/etc` o `/usr`. Esos archivos vienen en la **imagen**.

- Una **imagen** es un paquete con todos los archivos que necesita el contenedor, más los datos para arrancarlo, como qué comando correr. La imagen no cambia, y de una misma imagen puedes crear muchos contenedores.
- La imagen se arma por **capas**. Cada paso de la construcción que cambia archivos agrega una capa con solo esas diferencias. Por ejemplo, la imagen de nginx tiene una capa con Alpine, otra con nginx instalado y otras con su configuración. Mañana vas a ver de dónde salen esos pasos, en el Dockerfile.
- Las capas son de **solo lectura** y se comparten. Si dos imágenes parten de la misma capa de Alpine, tu computador la descarga y la guarda una sola vez. Cuando corres un contenedor, Docker le agrega encima una capa de escritura, que se pierde al borrar el contenedor.
- Por lo mismo, borrar un archivo en una capa nueva **no lo saca de las anteriores**. La capa nueva solo marca el archivo como borrado, pero sigue guardado más abajo.
- Por dentro, cada capa es un archivo `.tar`. Junto a las capas van dos archivos JSON: el **manifest**, que lista las capas, y la **config**, que dice cómo arrancar el contenedor. Este formato es el estándar **OCI** (Open Container Initiative), y por eso Docker, Podman y Kubernetes entienden las mismas imágenes.

**¿Quién corre los contenedores?** Docker es la herramienta que usas en la terminal, pero no crea los contenedores directamente. Le pasa el trabajo a **containerd**, que baja las imágenes y administra los contenedores. containerd, a su vez, usa **runc**, que crea los namespaces y cgroups que viste ayer.

Kubernetes no usa Docker. Se conecta directo con containerd mediante la **CRI** (Container Runtime Interface), la interfaz estándar para hablar con un runtime de contenedores. Para ver lo que corre ahí se usa **`crictl`**, una herramienta de línea de comandos que habla CRI.

## Manos a la obra

**1. Las capas de una imagen**

```bash
docker pull nginx:1.30-alpine
docker history nginx:1.30-alpine                                   # una línea por instrucción del Dockerfile
docker image inspect -f '{{json .RootFS.Layers}}' nginx:1.30-alpine # los digests de cada capa
```

- `docker pull` descarga la imagen. La primera vez, fíjate que baja varias partes por separado, una por capa.
- `docker history` muestra los pasos con que se construyó la imagen, del más nuevo al más antiguo, y cuánto pesa cada uno. Los pasos con `0B` no cambiaron archivos, solo datos como el comando de inicio, así que no agregan una capa.
- `docker image inspect` muestra los datos de una imagen en JSON, y `-f` elige uno. `RootFS.Layers` es la lista de capas, cada una identificada por su **digest**: un hash `sha256` calculado con su contenido. Si cambia un solo byte de la capa, cambia el digest.

**2. Abre la imagen**

```bash
rm -rf nginx && mkdir nginx && docker save nginx:1.30-alpine | tar -x -C nginx
ls nginx                  # oci-layout, index.json, blobs/
cat nginx/oci-layout
cat nginx/index.json
```

- La primera línea borra la carpeta `nginx` si ya existía y la crea de nuevo vacía.
- `docker save` exporta la imagen completa como un solo archivo `.tar`. En vez de guardarlo, el `|` se lo pasa a `tar -x`, que lo extrae en la carpeta `nginx` (eso indica `-C nginx`).
- `oci-layout` dice qué versión del formato OCI usa la carpeta.
- `index.json` es el punto de partida para leer la imagen.
- También vas a ver `manifest.json` y `repositories`. Docker los agrega para que la exportación funcione con su formato antiguo.

Dentro de `blobs/sha256/` está todo lo demás, y cada archivo se llama como su digest. El `index.json` apunta al manifest, y el manifest apunta a la config y a cada capa. Las capas son archivos tar, aunque no tengan la extensión `.tar`, y apiladas forman los archivos que ve el contenedor.

**3. Quién corre los contenedores de tu cluster**

<!-- tabs -->
#### Codespaces o tu computador

Tu cluster de `kind` corre dentro de un contenedor de Docker llamado `kind-control-plane`, que hace de nodo de Kubernetes. Adentro de ese nodo no hay Docker, solo containerd. Con `docker exec kind-control-plane` corres un comando dentro del nodo. Si ya no tienes el cluster del Día 0, créalo con `kind create cluster --wait 2m`.

```bash
docker exec kind-control-plane crictl ps       # los contenedores del cluster
docker exec kind-control-plane crictl images   # las imágenes que tiene containerd
docker exec kind-control-plane crictl info | head -20
```

#### Killercoda

Tu terminal ya está en un nodo del cluster, así que corre `crictl` directo, sin el `docker exec`. El cluster no usa el Docker que ves ahí: usa containerd.

```bash
crictl ps       # los contenedores del cluster
crictl images   # las imágenes que tiene containerd
crictl info | head -20
```
<!-- /tabs -->

- `crictl ps` lista los contenedores que corren en el nodo. Vas a ver piezas de Kubernetes, como `etcd` y `kube-apiserver`, que también son contenedores.
- `crictl images` lista las imágenes que containerd tiene guardadas. No son las mismas que muestra `docker images`, porque Docker y el cluster guardan sus imágenes por separado.
- `crictl info` muestra la configuración del runtime. Con `head -20` ves solo las primeras 20 líneas.

**Verifica**, en la misma carpeta donde creaste `nginx/`:

```bash
codeanding verify 2
```

## Reto extra: el secreto que nadie borró

Alguien publicó esta imagen y jura que borró el archivo de configuración con la API key:

```bash
docker run --rm ghcr.io/codeanding/adviento-dia-02
```

Puedes correrla para ver qué hace. Después encuentra el valor de `FLAG` sin `docker run` y sin herramientas extra, solo con `docker save` y `tar`.

```bash
codeanding verify 2 --extra --answer <FLAG>
```

> [!TIP]
> Un `rm` en otra capa no borra nada. Mañana vemos cómo pasar secretos al build sin que queden en la imagen, con `RUN --mount=type=secret`.

## Para seguir aprendiendo

- [OCI Image Spec](https://github.com/opencontainers/image-spec/blob/main/spec.md)
- [Debugging Kubernetes nodes with crictl](https://kubernetes.io/docs/tasks/debug/debug-cluster/crictl/)
