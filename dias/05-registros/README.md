# Día 5: Registros, tags y digest

**Hoy:** vas a subir tu imagen a Docker Hub y ver por qué en producción se usa el digest y no el tag. Es un día liviano.

## El concepto

Hasta ahora tu imagen vive solo en tu computador. Para que la use otra persona, un servidor o el cluster de Kubernetes de la próxima semana, tiene que estar en un registro.

- **Registro:** un servidor que guarda imágenes y las entrega cuando alguien las pide. Docker Hub es el que Docker usa por defecto, pero hay otros: GitHub Container Registry (`ghcr.io`), Amazon ECR y muchos más. Todos hablan el mismo protocolo (OCI Distribution), así que `docker push` y `docker pull` funcionan igual con cualquiera.
- **El nombre completo** de una imagen tiene esta forma: `registro/usuario/repo:tag`. Por ejemplo, `docker.io/TU_USUARIO/adviento-app:v1`. Si no escribes el registro, Docker asume `docker.io`. Si no escribes el tag, asume `latest`. Por eso `nginx` es en realidad `docker.io/library/nginx:latest`: las imágenes oficiales viven bajo `library`.
- **Repositorio:** la parte `usuario/repo`. En Docker Hub, todo lo que subes va bajo tu usuario, por eso hoy la imagen se llama `TU_USUARIO/adviento-app` y no solo `adviento-app`.
- **Tag:** una etiqueta que apunta a una imagen, como un marcador. Se puede mover: hoy `v1` apunta a una imagen, y si mañana alguien hace push con el mismo tag, pasa a apuntar a otra. `latest` tampoco significa "la más nueva", es solo el tag que se usa cuando no pones ninguno.
- **Digest:** el hash `sha256:…` del manifest de la imagen, el archivo del día 2 que lista su config y sus capas. Si cambia cualquier cosa de la imagen, cambia el digest. No se puede mover: `@sha256:…` siempre entrega exactamente lo mismo. Por eso en producción se despliega por digest, y por eso cosign firma por digest.
- **Una imagen, varias arquitecturas:** un Mac con Apple Silicon es `arm64`, y la mayoría de los servidores, Codespaces y Killercoda son `amd64`. Un binario compilado para una no corre en la otra. Un mismo tag puede apuntar a un **índice** que tiene una versión por arquitectura, y cada computador baja la suya. Eso es el reto extra de hoy.
- **Amazon ECR** funciona igual. Solo cambia el registro (`<cuenta>.dkr.ecr.<región>.amazonaws.com`) y que te autenticas con `aws ecr get-login-password` en vez de tu usuario de Docker Hub.

## Manos a la obra

**0. Inicia sesión en Docker Hub**

Para subir imágenes necesitas una cuenta. Si todavía no tienes una, créala gratis en [hub.docker.com](https://hub.docker.com/signup). Después inicia sesión desde tu terminal:

```bash
docker login
```

Sigue las instrucciones de la salida: según tu versión de Docker, escribes tu usuario y un token, o abres un link y pegas un código. Al final tiene que aparecer `Login Succeeded`. Docker guarda la sesión en tu computador, así que no tienes que volver a iniciarla cada vez. En el resto del día, usa tu usuario de Docker Hub en lugar de `TU_USUARIO`.

> [!TIP]
> Si ya habías usado Docker con otra cuenta, `docker login` usa la sesión guardada y no te pide datos. Para usar la tuya, cierra esa sesión con `docker logout` y entra con `docker login -u TU_USUARIO`.

**1. Sube tu imagen**

<!-- tabs -->
#### Codespaces o tu computador

Desde la raíz del repo, usa la imagen que armaste ayer:

```bash
docker tag adviento-app:dia4 TU_USUARIO/adviento-app:v1
docker push TU_USUARIO/adviento-app:v1
```

`docker tag` no copia la imagen. Le agrega un segundo nombre a la misma imagen, ahora con tu usuario delante, que es lo que Docker Hub necesita para saber dónde guardarla. `docker push` sube sus capas a Docker Hub y después el manifest.

#### Killercoda

Como la sesión se borra, clona el repo y vuelve a construir la imagen del día 4:

```bash
git clone https://github.com/codeanding/adviento-containers.git
cd adviento-containers
cat > app/Dockerfile <<'EOF'
FROM golang:1.27 AS build
WORKDIR /src
COPY go.mod ./
RUN go mod download
COPY *.go ./
RUN CGO_ENABLED=0 go build -o /app .

FROM gcr.io/distroless/static-debian13:nonroot
COPY --from=build /app /app
EXPOSE 8080
ENTRYPOINT ["/app"]
EOF
docker build -t TU_USUARIO/adviento-app:v1 app
docker push TU_USUARIO/adviento-app:v1
```

`cat > app/Dockerfile <<'EOF'` escribe en `app/Dockerfile` todo lo que viene hasta la línea `EOF`. Es el Dockerfile multi-stage y distroless del día 4. Aquí la imagen se construye directo con tu usuario en el nombre, así que no hace falta `docker tag`.
<!-- /tabs -->

La última línea del push se ve así:

```
v1: digest: sha256:199d8186…ba6b8 size: 3233
```

Copia el digest completo, desde `sha256:` hasta antes de `size`. Lo vas a usar en el paso 3.

> [!TIP]
> Si vuelves a hacer push de una imagen que ya está arriba, verás `Layer already exists` en cada capa. Docker Hub ya las tiene y no las sube de nuevo.

**2. Mueve el tag**

Construye la imagen de nuevo agregándole un label (`--label retoque=1`), que es metadata, y súbela **con el mismo tag**. El label cambia la imagen sin tocar la app:

```bash
docker build --label retoque=1 -t TU_USUARIO/adviento-app:v1 app
docker push TU_USUARIO/adviento-app:v1
docker buildx imagetools inspect TU_USUARIO/adviento-app:v1
```

Un **label** es un dato de texto que va en la config de la imagen, como el autor o la versión. Agregarlo cambia la config, y con eso cambia el manifest y su digest. Las capas son las mismas, por eso el push dice `Layer already exists` y solo sube lo que cambió.

`docker buildx imagetools inspect` le pregunta al registro, no a tu computador, a qué apunta el tag. En `Digest` vas a ver un valor distinto al que copiaste en el paso 1. Si además aparece una lista `Manifests` con una entrada `unknown/unknown`, es metadata de cómo se construyó la imagen (una attestation), no otra arquitectura.

El tag es el mismo, el digest no. Quien haga `docker pull TU_USUARIO/adviento-app:v1` ahora recibe algo distinto de lo que recibía antes del segundo push. En un cluster eso puede significar que un nodo corre la versión vieja y otro la nueva, con el mismo nombre.

**3. Pide la imagen por digest**

```bash
docker pull TU_USUARIO/adviento-app@sha256:<el-digest-del-paso-1>
```

Reemplaza `sha256:<el-digest-del-paso-1>` por el digest que copiaste, que ya empieza con `sha256:`. Va con `@` en vez de `:` porque estás pidiendo un digest, no un tag. Lo que recibes es la versión original, aunque el tag se haya movido.

Si la salida dice `Image is up to date`, es porque esa versión ya estaba en tu computador: es la misma imagen que construiste ayer.

> [!IMPORTANT]
> Deja `TU_USUARIO/adviento-app:v1` publicada. La vas a usar desde el día 9.

> [!NOTE]
> Si tu computador es un Mac con Apple Silicon, tu imagen queda solo para `arm64`. Si más adelante trabajas en Codespaces o Killercoda, que son `amd64`, haz el reto extra de hoy o usa la imagen de respaldo `ghcr.io/codeanding/adviento-app:v1`.

**Verifica:**

```bash
codeanding verify 5 --image TU_USUARIO/adviento-app:v1
```

Con `--image` le dices al CLI qué imagen revisar. El CLI le pregunta a Docker Hub por el tag y busca en tus imágenes locales el digest de la versión anterior.

## Reto extra: una imagen, dos arquitecturas

Publica `TU_USUARIO/adviento-app:multi` para **`linux/amd64` y `linux/arm64`**, sin QEMU. Go compila para otra arquitectura sin emular nada.

Pistas:
- QEMU es un emulador: permite construir para otra arquitectura, pero lento. No lo necesitas porque Go puede compilar para otra arquitectura con las variables `GOOS` y `GOARCH`.
- `--platform=$BUILDPLATFORM` en el `FROM` de la etapa de build hace que esa etapa corra en la arquitectura de tu computador.
- Con `ARG TARGETOS TARGETARCH`, buildx le pasa al Dockerfile la arquitectura para la que está construyendo en ese momento.
- Según cómo esté configurado Docker, el builder que trae por defecto puede no armar imágenes de varias arquitecturas. Para que funcione en cualquier entorno, crea uno con `docker buildx create` y el driver `docker-container`.

```bash
codeanding verify 5 --extra --image TU_USUARIO/adviento-app:multi
```

## Para seguir aprendiendo

- [Multi-platform builds](https://docs.docker.com/build/building/multi-platform/)
- [Amazon ECR: push de una imagen](https://docs.aws.amazon.com/AmazonECR/latest/userguide/docker-push-ecr-image.html)
