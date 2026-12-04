# Día 4: Imágenes seguras

**Hoy:** vas a escanear tu imagen, pasarla a distroless con un usuario no root y sacar su lista de ingredientes (SBOM).

## El concepto

Ayer bajaste tu imagen de cerca de 1 GB a unos pocos MB. Hoy la miras desde la seguridad: qué trae adentro, con qué permisos corre y qué problemas conocidos tiene.

- **CVE:** cuando alguien encuentra una falla de seguridad en un programa o librería, se publica con un código, por ejemplo `CVE-2024-45337`, y una severidad: `LOW`, `MEDIUM`, `HIGH` o `CRITICAL`. Una vulnerabilidad conocida es una falla que ya tiene código y que cualquiera puede buscar.
- **Menos paquetes, menos vulnerabilidades.** Cada paquete que va en la imagen puede traer CVEs, aunque tu app no lo use, y te toca parchearlo igual. Una imagen **distroless** trae solo lo necesario para correr tu app: no tiene shell (`sh`), ni gestor de paquetes (`apk`, `apt`), ni comandos como `ls` o `curl`. Si alguien logra entrar al contenedor, tampoco tiene herramientas para seguir.
- **Usuario no root.** Por defecto, un contenedor corre como `root`, el usuario con todos los permisos. Si alguien toma el control de tu app, conviene que tenga los menos permisos posibles. En Linux cada usuario tiene un número llamado UID: `root` es el 0, y las imágenes `:nonroot` de distroless usan el 65532, un usuario sin privilegios.
- **Trivy** es un escáner de vulnerabilidades. Lee qué paquetes y qué versiones trae tu imagen, tanto del sistema como de las dependencias de tu app, y los compara con una base de CVEs conocidos.
- **SBOM** (Software Bill of Materials) es la lista de ingredientes de tu imagen: cada paquete con su versión, en un formato estándar como CycloneDX o SPDX. Sirve para el día en que se publica un CVE nuevo: buscas en tus SBOM y sabes de inmediato qué imágenes lo tienen, sin reconstruir nada.
- **Caso real:** en marzo de 2026 alguien comprometió el sistema con que Trivy publica sus versiones y subió versiones con malware (CVE-2026-33634). La misma herramienta de seguridad sirvió para distribuir el ataque. Por eso conviene fijar versiones y revisar lo que instalas: en el Adviento usamos Trivy v0.76.2.

## Manos a la obra

**0. Prepara Trivy**

<!-- tabs -->
#### Codespaces

Trivy ya viene instalado. Entra a la carpeta de la app:

```bash
cd app
```

#### Tu computador

Entra a la carpeta de la app y usa Trivy desde su imagen oficial, con la versión fija, sin instalar nada:

```bash
cd app
alias trivy='docker run --rm -v /var/run/docker.sock:/var/run/docker.sock -v trivy-cache:/root/.cache -v "$PWD":/work -w /work aquasec/trivy:0.76.2'
```

#### Killercoda

Como la sesión se borra, clona el repo, prepara Trivy desde su imagen oficial y vuelve a crear el `Dockerfile` del día 3:

```bash
git clone https://github.com/codeanding/adviento-containers.git
cd adviento-containers/app
alias trivy='docker run --rm -v /var/run/docker.sock:/var/run/docker.sock -v trivy-cache:/root/.cache -v "$PWD":/work -w /work aquasec/trivy:0.76.2'
cat > Dockerfile <<'EOF'
FROM golang:1.27 AS build
WORKDIR /src
COPY go.mod ./
RUN go mod download
COPY *.go ./
RUN CGO_ENABLED=0 go build -o /app .

FROM alpine:3.24
COPY --from=build /app /app
EXPOSE 8080
ENTRYPOINT ["/app"]
EOF
```
<!-- /tabs -->

Si usas el `alias` (en tu computador o en Killercoda), cada vez que escribas `trivy` se corre Trivy dentro de un contenedor:

- `-v /var/run/docker.sock:/var/run/docker.sock` le da acceso a tu Docker, para que vea las imágenes que construiste.
- `-v trivy-cache:/root/.cache` guarda su base de vulnerabilidades en un volumen, así no la descarga en cada escaneo.
- `-v "$PWD":/work -w /work` monta tu carpeta actual dentro del contenedor, para que los archivos que genere, como el SBOM del paso 3, queden en tu carpeta.

El `alias` dura solo en esa terminal. Si abres otra, vuelve a pegarlo.

La primera vez Trivy descarga su base de vulnerabilidades, así que tarda un minuto.

**1. Escanea la imagen inicial**

```bash
docker build -f Dockerfile.inicial -t adviento-app:mala .
trivy image --severity HIGH,CRITICAL adviento-app:mala
```

`trivy image` escanea una imagen, y `--severity HIGH,CRITICAL` muestra solo las vulnerabilidades altas y críticas, para no ahogarte en las menores.

La salida muestra más de 100 vulnerabilidades altas o críticas, en una tabla por cada parte de la imagen. Las columnas más útiles son:

- `Library`: el paquete que tiene la falla.
- `Vulnerability`: el código del CVE.
- `Installed Version`: la versión que trae tu imagen.
- `Fixed Version`: la versión que la corrige. Si está vacía, todavía no hay arreglo.

Casi ninguna es de tu código: vienen con `golang:1.27`, que trae un sistema operativo completo y todas las herramientas de Go.

**2. Pásala a distroless y no root**

En tu `Dockerfile` del día 3, cambia el `FROM` de la etapa final. Donde dice `FROM alpine:3.24`, pon:

```dockerfile
FROM gcr.io/distroless/static-debian13:nonroot
```

- `static` es la variante para binarios estáticos, como el que armaste ayer con `CGO_ENABLED=0`: no trae ni las librerías del sistema.
- `debian13` es la versión de Debian de la que salen sus pocos archivos.
- `nonroot` hace que la imagen corra con el usuario 65532.

La etapa de compilación no cambia.

```bash
docker build -t adviento-app:dia4 .
trivy image --severity HIGH,CRITICAL adviento-app:dia4
docker image inspect -f '{{.Config.User}}' adviento-app:dia4   # 65532
docker run --rm --entrypoint sh adviento-app:dia4               # falla: no hay shell
```

- El escaneo ahora muestra solo el `Report Summary`, con `0` en la columna `Vulnerabilities` para la parte de Debian y para tu binario (`gobinary`).
- `docker image inspect` muestra la configuración de la imagen, y `-f '{{.Config.User}}'` filtra solo el usuario con que corre.
- `--entrypoint sh` reemplaza el programa con que arranca el contenedor por `sh`, una shell. El error es lo esperado: es la prueba de que no hay shell adentro.

Para comprobar que la app sigue funcionando, córrela con `docker run --rm -p 8080:8080 adviento-app:dia4`, prueba con `curl localhost:8080` en otra terminal y detenla con Ctrl+C.

**3. La lista de ingredientes**

```bash
trivy image --format cyclonedx -o sbom.json adviento-app:dia4
grep -o '"name": *"[^"]*"' sbom.json | sort -u
```

- `--format cyclonedx -o sbom.json` le pide a Trivy el SBOM en formato CycloneDX, guardado en `sbom.json`, en vez de la tabla de vulnerabilidades.
- El SBOM es un JSON largo. `grep -o` saca solo los campos `"name"` y `sort -u` los ordena y quita los repetidos.
- Entre esos nombres están los ingredientes de la imagen: unos pocos paquetes de Debian (`base-files`, `ca-certificates`, `netbase`, `tzdata`), el módulo de tu app (`github.com/codeanding/adviento-containers/app`) y `stdlib`, la librería estándar de Go. También aparecen nombres que no son paquetes, como quienes mantienen cada paquete en Debian o campos internos de Trivy (`aquasecurity:trivy:...`).

**Verifica**, desde la carpeta `app`:

```bash
codeanding verify 4
```

Cuando termines, vuelve a la raíz del repo con `cd ..`. Si vas a hacer el reto extra, hazlo antes, desde `app`.

## Reto extra: firma tu imagen

Firmar una imagen es como ponerle un sello: quien la descarga puede comprobar que la hiciste tú y que nadie la cambió después. **cosign** firma con un par de claves: la **privada** firma y la guardas tú; la **pública** verifica y la puedes compartir.

Firma `adviento-app:dia4` con cosign y verifica la firma. Primero instala cosign v3.1.6:

<!-- tabs -->
#### Codespaces

Ya viene instalado.

#### Tu computador

En macOS, con Homebrew:

```bash
brew install cosign
```

Homebrew instala la versión más reciente. Revisa con `cosign version` que sea 3.x.

En Linux o WSL2, descárgalo y revisa su checksum:

```bash
curl -fsSLO https://github.com/sigstore/cosign/releases/download/v3.1.6/cosign-linux-amd64
curl -fsSLo cosign_checksums.txt https://github.com/sigstore/cosign/releases/download/v3.1.6/cosign_checksums.txt
grep " cosign-linux-amd64$" cosign_checksums.txt | sha256sum -c -
sudo install -m 0755 cosign-linux-amd64 /usr/local/bin/cosign
```

#### Killercoda

```bash
curl -fsSLO https://github.com/sigstore/cosign/releases/download/v3.1.6/cosign-linux-amd64
curl -fsSLo cosign_checksums.txt https://github.com/sigstore/cosign/releases/download/v3.1.6/cosign_checksums.txt
grep " cosign-linux-amd64$" cosign_checksums.txt | sha256sum -c -
install -m 0755 cosign-linux-amd64 /usr/local/bin/cosign
```
<!-- /tabs -->

Después levanta un registro local y sube tu imagen. Si el contenedor `registro` ya existe, arráncalo con `docker start registro`:

```bash
docker run -d --name registro -p 5001:5000 registry:3
docker tag adviento-app:dia4 localhost:5001/adviento-app:dia4
docker push localhost:5001/adviento-app:dia4
```

- La firma se guarda en un registro, junto a la imagen, así que primero necesitas uno. `registry:3` es un registro de imágenes que corre en un contenedor, y `-p 5001:5000` lo deja disponible en el puerto 5001 de tu computador.
- `docker tag` le pone a tu imagen un nombre nuevo que empieza con `localhost:5001/`. Esa primera parte del nombre le dice a Docker a qué registro subirla.
- `docker push` la sube. Al final, la salida muestra el **digest** de la imagen, que empieza con `sha256:`.

Ahora te toca a ti:

1. Crea un par de claves con cosign, en la carpeta `app`. Te pide una contraseña para proteger la clave privada; para el reto puedes dejarla vacía.
2. Firma la imagen **por digest**, no por tag: `localhost:5001/adviento-app@sha256:...`. La razón la vemos mañana.
3. Verifica la firma con tu clave pública.

Pista: por defecto, cosign también publica un registro de la firma en el log de transparencia público de Sigstore, que no se puede borrar. Para una imagen de práctica en un registro local no hace falta. Mira `--tlog-upload` y `--use-signing-config` en `cosign sign --help`. La segunda va a mostrar un aviso de que está deprecada; para hoy funciona igual.

```bash
codeanding verify 4 --extra
```

Después vuelve a la raíz del repo con `cd ..`.

## Para seguir aprendiendo

- [Distroless](https://github.com/GoogleContainerTools/distroless)
- [Firmar contenedores con cosign](https://docs.sigstore.dev/cosign/signing/signing_with_containers/)
