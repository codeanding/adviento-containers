# Día 6: Contenerizar tu propia app (reto del fin de semana)

Llegamos al primer fin de semana del Adviento, y hoy toca juntar todo lo que vimos en una app tuya. Puede estar en el lenguaje que quieras (sí, esa API que dejaste a medias en GitHub también cuenta).

Si no tienes ninguna a mano, no te preocupes: más abajo te dejo una app pequeña en Node.js para que partas desde ahí.

## El concepto

Contenerizar una app significa escribir un `Dockerfile` con las instrucciones para que cualquier computador con Docker la corra de la misma forma. Durante la semana vimos cada pieza por separado:

- El día 3 armamos un `Dockerfile` multi-stage, con una etapa para compilar o instalar dependencias y otra más liviana para correr, y agregamos un `.dockerignore` para dejar fuera de la imagen lo que no hace falta.
- El día 4 hicimos que la imagen corriera con un usuario sin privilegios y la revisamos con Trivy.
- El día 5 la publicamos en un registro con un tag que indica la versión.

Esta vez el código es tuyo, así que te toca decidir qué imagen base usar y qué copiar en cada etapa.

## El reto

Tu app tiene que estar en un repo público de GitHub, con un `Dockerfile` que cumpla estos puntos:

| | Requisito | Lo vimos el |
|---|---|---|
| 1 | Construye sin errores con `docker build .` desde la raíz del repo | día 3 |
| 2 | Usa **multi-stage** | día 3 |
| 3 | Tiene **`.dockerignore`** | día 3 |
| 4 | Corre con un **usuario que no es root** | día 4 |
| 5 | La imagen no tiene vulnerabilidades **CRITICAL** según Trivy | día 4 |
| 6 | Está publicada en Docker Hub **con un tag que no es `latest`** | día 5 |
| 7 | Responde por HTTP en el puerto que declara con `EXPOSE` | día 3 |

Además, el `README.md` tiene que incluir una línea que explique cómo correrla.

> [!IMPORTANT]
> Para revisar el punto 7, el CLI corre tu imagen sin variables de entorno ni base de datos y hace un `GET /`. Esa ruta tiene que devolver un código 2xx o 3xx (por ejemplo `200`) en menos de 10 segundos. Si tu app usa una base de datos, por ahora basta con que `/` responda algo sin conectarse a ella. El día 13 vas a desplegar esta misma app en Kubernetes.

## Paso a paso

**0. Prepara tu repo**

Crea un repo público en [github.com/new](https://github.com/new) y marca la opción **Add a README file**. Si tu app ya está en un repo público, puedes usar ese mismo.

<!-- tabs -->
#### Codespaces

Esta vez el Codespace se abre en tu repo, no en el del Adviento. En la página de tu repo, entra a **Code → Codespaces → Create codespace on main**. De esta forma vas a poder hacer `git push` sin configurar nada más. Este Codespace trae Docker, pero no tu sesión de Docker Hub, así que vuelve a iniciar sesión:

```bash
docker login
```

No olvides detener el Codespace del Adviento mientras usas este, así no gastas horas en los dos al mismo tiempo.

#### Tu computador

Clona tu repo y entra a la carpeta:

```bash
git clone https://github.com/TU_USUARIO/TU_REPO.git
cd TU_REPO
```

#### Killercoda

Para hacer `git push` desde Killercoda tendrías que configurar tus credenciales de GitHub en una sesión que se borra al terminar, así que te recomiendo armar la app en Codespaces o en tu computador. Lo que sí puedes hacer en Killercoda es verificar el reto, porque el CLI solo necesita que el repo y la imagen sean públicos.
<!-- /tabs -->

**1. Si no tienes una app, usa esta**

Es un servidor web pequeño hecho con Express que responde en la ruta `/`. Crea estos dos archivos en la raíz de tu repo:

```bash
cat > package.json <<'EOF'
{
  "name": "mi-app",
  "version": "1.0.0",
  "main": "index.js",
  "dependencies": {
    "express": "^5.3.0"
  }
}
EOF

cat > index.js <<'EOF'
const express = require('express');

const app = express();
const port = process.env.PORT || 3000;

app.get('/', (req, res) => {
  res.send('Hola desde mi contenedor\n');
});

app.listen(port, '0.0.0.0', () => {
  console.log(`Escuchando en el puerto ${port}`);
});
EOF
```

Fíjate que la app escucha en `0.0.0.0`, es decir, en todas las interfaces de red. Dentro de un contenedor esto importa mucho, porque si escuchara solo en `localhost` aceptaría conexiones desde el mismo contenedor y ninguna de las que llegan desde fuera con `-p`.

**2. Escribe el Dockerfile**

Para la app de ejemplo:

```dockerfile
# Etapa 1: instala las dependencias
FROM node:26-slim AS deps
WORKDIR /app
COPY package*.json ./
RUN npm install --omit=dev

# Etapa 2: solo lo necesario para correr
FROM gcr.io/distroless/nodejs26-debian13:nonroot
WORKDIR /app
COPY --from=deps /app/node_modules ./node_modules
COPY --chmod=644 index.js ./
EXPOSE 3000
CMD ["index.js"]
```

- La primera etapa usa la imagen oficial de Node.js para instalar Express con `npm`. `--omit=dev` deja fuera las dependencias que solo sirven para desarrollar.
- La segunda etapa usa la imagen distroless de Node.js, que trae Node pero no incluye `npm` ni una shell. Su tag `:nonroot` corre con el usuario 65532. En esta etapa solo copiamos `node_modules` y tu código.
- `COPY` mantiene los permisos que el archivo tiene en tu computador. Si solo tu usuario puede leerlo (como pasa en Killercoda), el usuario 65532 no va a poder abrirlo y la app va a fallar con `EACCES`. Con `--chmod=644` el archivo queda legible para todos dentro de la imagen.
- En la distroless de Node el programa que arranca ya es `node`, por eso en el `CMD` basta con poner el nombre del archivo.

Si tu app está en otro lenguaje, la idea se mantiene: una etapa con las herramientas para compilar o instalar, y otra con lo mínimo para correr. Te dejo algunas pistas:

- **Go o Rust:** compila un binario estático y córrelo en `gcr.io/distroless/static-debian13:nonroot`, como el día 4.
- **Python:** instala las dependencias con `pip install --target` en una etapa con `python:3.15-slim` y cópialas a la siguiente. Si la imagen final no es distroless, crea un usuario con `useradd` y cámbiate a él con `USER`.
- **Java:** compila con la imagen de Maven o Gradle y corre el `.jar` en una imagen que traiga solo el JRE.

**3. Agrega el `.dockerignore`**

```bash
printf 'node_modules\n.git\nDockerfile\n.dockerignore\n*.md\n' > .dockerignore
```

Agregamos `node_modules` porque las dependencias se instalan dentro de la imagen, y las de tu computador podrían ser de otro sistema operativo. Ajusta la lista según tu lenguaje, por ejemplo con `__pycache__` y `.venv` en Python, o `target` en Java.

**4. Construye y prueba**

```bash
docker build -t TU_USUARIO/mi-app:v1 .
docker run --rm -p 3000:3000 TU_USUARIO/mi-app:v1
```

Abre otra terminal y corre `curl localhost:3000`. La salida debería ser `Hola desde mi contenedor`. Cuando termines, detén la app con Ctrl+C. Si tu app usa otro puerto, cambia el `3000` en los dos lados de `-p` y también en el `EXPOSE`.

Revisa además con qué usuario corre, igual que el día 4:

```bash
docker image inspect -f '{{.Config.User}}' TU_USUARIO/mi-app:v1   # 65532, no vacío ni root
```

**5. Escanea con Trivy**

Vamos a usar Trivy igual que el día 4. En el Codespace del Adviento ya viene instalado. Si estás en otro entorno, primero crea el alias del día 4 y después escanea:

```bash
trivy image --severity CRITICAL TU_USUARIO/mi-app:v1
```

Al principio de la salida aparece el `Report Summary`, con una fila por cada parte de la imagen. Si todas tienen `0` en la columna `Vulnerabilities`, tu imagen no tiene vulnerabilidades CRITICAL. Si alguna tiene más, más abajo vas a ver el detalle. Revisa la columna `Fixed Version`, porque ahí aparece la versión que lo corrige. En general basta con usar una imagen base más nueva o actualizar la dependencia.

**6. Publica la imagen y sube tu código**

```bash
docker push TU_USUARIO/mi-app:v1
printf '\n    docker run --rm -p 3000:3000 TU_USUARIO/mi-app:v1\n' >> README.md
git add .
git commit -m "Contenerizar la app"
git push
```

La línea que agregamos al `README.md` sirve para que cualquier persona sepa cómo correr tu app. Recuerda cambiar `TU_USUARIO`, el nombre de la imagen y el puerto por los tuyos.

> [!NOTE]
> Si construiste la imagen en un Mac con Apple Silicon y vas a verificar desde Codespaces o Killercoda, publícala también para `amd64`, como en el reto extra del día 5. De lo contrario no va a poder correr en esos entornos.

## Verifica

Corre este comando desde el entorno donde tienes el CLI conectado:

```bash
codeanding verify 6 --repo https://github.com/TU_USUARIO/TU_REPO --image TU_USUARIO/mi-app:v1
```

El CLI lee los archivos de tu repo en GitHub, descarga tu imagen de Docker Hub, la corre unos segundos para probar el puerto del `EXPOSE` y la escanea con Trivy. La primera vez puede tardar uno o dos minutos, porque Trivy tiene que descargar su base de vulnerabilidades. Si falta algún punto, la salida te lo indica junto con una pista para arreglarlo.

## Comparte

Cuando pases el reto, la plataforma te prepara una imagen para compartir en LinkedIn. Me encantaría saber qué app contenerizaste y cuánto pesa tu imagen, así que cuéntalo en tu post con `#AdvientoContainers`.

Si algo no te funciona, deja tu pregunta en el [hilo del día 6](https://github.com/codeanding/adviento-containers/discussions).

Mañana empezamos con Kubernetes y vas a armar tu primer cluster de 3 nodos.
