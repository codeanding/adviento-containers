# Día 3: Un buen Dockerfile

**Hoy:** vas a tomar un Dockerfile que funciona pero pesa 1 GB y tarda en cada build, y lo vas a dejar rápido y liviano.

## El concepto

Ayer viste que una imagen es una pila de capas. Esas capas salen de un **Dockerfile**, un archivo de texto con los pasos para armar la imagen, uno por línea. Este es el `Dockerfile.inicial` de la app del Adviento:

```dockerfile
FROM golang:1.27
WORKDIR /src
COPY . .
RUN go build -o /usr/local/bin/app .
EXPOSE 8080
CMD ["app"]
```

- `FROM` elige la imagen de partida. Aquí es `golang:1.27`, que trae Go instalado.
- `WORKDIR /src` crea la carpeta `/src` dentro de la imagen y se mueve ahí, como un `cd`.
- `COPY . .` copia los archivos de tu carpeta a la carpeta actual de la imagen.
- `RUN` corre un comando durante la construcción. Aquí compila la app.
- `EXPOSE 8080` anota que la app escucha en el puerto 8080. Es solo documentación, no abre el puerto.
- `CMD` es el comando que corre el contenedor al arrancar.

`docker build` lee el Dockerfile y arma la imagen. `RUN` y `COPY` agregan una capa cada uno, porque cambian archivos, y las otras instrucciones solo guardan datos en la config.

Ese Dockerfile funciona, pero tiene tres problemas: es lento, pesa cerca de 1 GB y se lleva archivos que no necesita. Se arreglan con estas ideas:

- **Caché de capas:** al construir de nuevo, Docker reutiliza una capa si la instrucción y sus archivos no cambiaron. Pero si una capa cambia, todas las que vienen después se vuelven a construir. Por eso el orden importa: primero va lo que cambia poco, como las dependencias, y al final lo que cambia siempre, que es tu código.
- **`.dockerignore`:** el último `.` de `docker build` es la carpeta que Docker recibe para construir, y se llama **contexto**. Todo lo que está ahí se manda al build, incluidos `.git`, videos o `node_modules`, y cualquier cambio en esos archivos rompe la caché del `COPY . .`. El `.dockerignore` lista, una por línea, las carpetas y archivos que no se mandan.
- **Multi-stage:** un Dockerfile puede tener varias etapas, cada una con su propio `FROM`. Compilas en una imagen grande que tiene todas las herramientas, y después copias solo el programa ya compilado a una imagen chica. Las herramientas de compilación no llegan a la imagen final.
- **Secretos en el build:** un token que copias con `COPY` o pasas con `ARG` queda guardado en una capa, como viste ayer. Para usarlo sin que quede en la imagen está `RUN --mount=type=secret,id=token`, que monta el token solo durante ese paso. Se lo pasas al build con `docker build --secret id=token,src=token.txt .`

## Manos a la obra

Usamos la app del Adviento, en [`app/`](../../app/). Mira su [`Dockerfile.inicial`](../../app/Dockerfile.inicial): está mal hecho a propósito.

<!-- tabs -->
#### Codespaces o tu computador

Desde la raíz del repo, entra a la carpeta de la app:

```bash
cd app
```

#### Killercoda

Clona el repo y entra a la carpeta de la app:

```bash
git clone https://github.com/codeanding/adviento-containers.git
cd adviento-containers/app
```
<!-- /tabs -->

**1. El punto de partida**

```bash
mkdir -p notas && head -c 30000000 /dev/urandom > notas/grabacion.mov   # 30 MB que nadie necesita en la imagen
docker build -f Dockerfile.inicial -t adviento-app:mala .
docker image ls adviento-app
```

- `head -c 30000000 /dev/urandom` saca 30 millones de bytes al azar y los guarda en `notas/grabacion.mov`. Es un archivo de relleno, como el video que alguien deja olvidado en la carpeta.
- `docker build` construye la imagen. `-f Dockerfile.inicial` le dice qué Dockerfile usar, porque por defecto busca uno llamado `Dockerfile`. `-t adviento-app:mala` le pone nombre y tag a la imagen, y el `.` final es el contexto, la carpeta actual.
- `docker image ls adviento-app` lista las imágenes con ese nombre y muestra cuánto pesan.

La imagen pesa cerca de 1 GB, porque lleva Go completo y el archivo de relleno. Ahora agrega un comentario al final de `main.go`, por ejemplo `// probando la caché`, y vuelve a construir. Fíjate qué pasos muestran `CACHED`, que significa que Docker reutilizó esa capa, y cuáles no. No cambies el saludo de la app: los días 10, 17 y 20 revisan ese texto.

**2. Arréglalo**

Crea un `Dockerfile` en esta carpeta (es el tuyo y lo vas a usar el resto del mes) que:
- Copie `go.mod` y corra `go mod download` **antes** de copiar el código.
- Use **dos etapas**: `golang:1.27` para compilar (con `CGO_ENABLED=0`) y `alpine:3.24` para correr.
- Deje el binario en la ruta `/app` de la imagen final. El día 16 lo busca ahí.
- Declare el puerto de la app con `EXPOSE 8080`.
- Tenga un `.dockerignore` que deje fuera `notas/` y `.git`.

Si nunca has escrito un Dockerfile de dos etapas, parte con este esqueleto y completa cada comentario con la instrucción que corresponde:

```dockerfile
# Etapa 1: compilar
FROM golang:1.27 AS build
WORKDIR /src
# copia go.mod y descarga las dependencias con go mod download
# copia el resto del código
# compila: RUN CGO_ENABLED=0 go build -o /app .

# Etapa 2: correr
FROM alpine:3.24
# copia el binario desde la etapa build: COPY --from=build /app /app
EXPOSE 8080
CMD ["/app"]
```

- `AS build` le pone nombre a la primera etapa, y `COPY --from=build` copia un archivo desde esa etapa. Lo demás de la etapa 1 no llega a la imagen final.
- `CGO_ENABLED=0` hace que Go arme un binario que no depende de librerías del sistema, así que funciona en Alpine aunque no tenga las mismas librerías que la imagen de Go.
- Copiar `go.mod` y descargar las dependencias antes del código hace que esa capa quede en caché mientras no cambies las dependencias.

```bash
docker build -t adviento-app:dia3 .
docker run --rm -p 8080:8080 adviento-app:dia3
```

`--rm` borra el contenedor cuando lo detienes, y `-p 8080:8080` conecta el puerto 8080 de tu computador con el 8080 del contenedor. En otra terminal, prueba la app con `curl localhost:8080`, y detén el contenedor con Ctrl+C en la primera. Agrega otro comentario a `main.go` y mira cuánto tarda ahora el build.

**Verifica**, desde la carpeta `app`:

```bash
codeanding verify 3
```

Cuando termines, vuelve a la raíz del repo con `cd ..`. Si vas a hacer el reto extra, hazlo antes, desde `app`.

## Reto extra: menos de 15 MB

Deja `adviento-app:dia3-extra` en **menos de 15 MB**, respondiendo en el puerto 8080. Pista: un binario de Go estático no necesita sistema operativo.

Escríbelo en un archivo aparte, por ejemplo `Dockerfile.extra`, para no tocar tu `Dockerfile`:

```bash
docker build -f Dockerfile.extra -t adviento-app:dia3-extra .
codeanding verify 3 --extra
```

Después vuelve a la raíz del repo con `cd ..`.

## Para seguir aprendiendo

- [Multi-stage builds](https://docs.docker.com/build/building/multi-stage/)
- [Optimizar la caché](https://docs.docker.com/build/cache/optimize/)
