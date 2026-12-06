# Día 6: Contenerizar tu propia app (reto del fin de semana)

**Hoy:** vas a juntar todo lo de la semana en una app tuya. Cualquier lenguaje: un proyecto personal, el backend de un curso, la API que tienes abandonada en GitHub.

Si no tienes una, más abajo hay una app mínima en Node.js que puedes usar como punto de partida.

## El concepto

Contenerizar una app es escribir las instrucciones para que cualquier computador con Docker la pueda correr igual: el `Dockerfile`. En la semana viste cada pieza por separado. Hoy las juntas:

- **Día 3:** un `Dockerfile` multi-stage, con una etapa para compilar o instalar dependencias y otra más chica para correr, y un `.dockerignore` para no meter en la imagen lo que no hace falta.
- **Día 4:** una imagen que corre con un usuario sin privilegios y sin vulnerabilidades graves conocidas.
- **Día 5:** la imagen publicada en un registro, con un tag que diga qué versión es.

La diferencia con los días anteriores es que ahora el código es tuyo, así que vas a tener que decidir qué imagen base usar y qué copiar a cada etapa.

## El reto

Tu app tiene que estar en un **repo público de GitHub** con un `Dockerfile` que cumpla:

| | Requisito | Lo vimos el |
|---|---|---|
| 1 | Construye sin errores con `docker build .` desde la raíz del repo | día 3 |
| 2 | Usa **multi-stage** | día 3 |
| 3 | Tiene **`.dockerignore`** | día 3 |
| 4 | Corre con un **usuario que no es root** | día 4 |
| 5 | La imagen no tiene vulnerabilidades **CRITICAL** según Trivy | día 4 |
| 6 | Está publicada en Docker Hub **con un tag que no es `latest`** | día 5 |
| 7 | Responde por HTTP en el puerto que declara con `EXPOSE` | día 3 |

Y un `README.md` que diga cómo correrla, en una línea.

> [!IMPORTANT]
> Para revisar el punto 7, el CLI corre tu imagen sin variables de entorno ni base de datos y hace un `GET /`. La ruta `/` tiene que responder con un código 2xx o 3xx (por ejemplo `200`) dentro de 10 segundos. Si tu app necesita una base de datos, por ahora basta con que `/` responda algo sin conectarse a ella. La vas a desplegar en Kubernetes el día 13.

## Paso a paso

**0. Prepara tu repo**

Crea un repo **público** en [github.com/new](https://github.com/new) y marca **Add a README file**. Si ya tienes la app en un repo público, usa ese.

<!-- tabs -->
#### Codespaces

Abre un Codespace **en tu repo**, no en el del Adviento: en la página de tu repo, **Code → Codespaces → Create codespace on main**. Así puedes hacer `git push` a tu repo sin configurar nada. Ese Codespace trae Docker, pero no tu sesión de Docker Hub, así que inicia sesión otra vez:

```bash
docker login
```

Detén el Codespace del Adviento mientras usas este, para no gastar horas en los dos.

#### Tu computador

Clona tu repo y entra a la carpeta:

```bash
git clone https://github.com/TU_USUARIO/TU_REPO.git
cd TU_REPO
```

#### Killercoda

Para hacer `git push` a tu repo desde Killercoda tendrías que configurar credenciales de GitHub en una sesión que se borra. Para este reto es más simple armar la app en Codespaces o en tu computador. Desde Killercoda sí puedes verificar, porque el CLI solo necesita que el repo y la imagen sean públicos.
<!-- /tabs -->

**1. Si no tienes una app, usa esta**

Es un servidor web con Express que responde en `/`. Crea los dos archivos en la raíz de tu repo:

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

La app escucha en `0.0.0.0`, que significa "en todas las interfaces de red". Dentro de un contenedor eso es importante: si escucha solo en `localhost`, acepta conexiones que vienen de dentro del mismo contenedor y nada de lo que llega con `-p` desde fuera.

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
- La segunda etapa usa la distroless de Node.js: trae Node, pero no `npm` ni shell, y su tag `:nonroot` corre con el usuario 65532. Solo copia `node_modules` y tu código.
- `COPY` mantiene los permisos que el archivo tiene en tu computador. Si solo tu usuario puede leerlo, como pasa en Killercoda, el usuario 65532 no puede abrirlo y la app falla con `EACCES`. `--chmod=644` deja el archivo legible para todos dentro de la imagen.
- En la distroless de Node, el programa que arranca ya es `node`, por eso el `CMD` es solo el nombre del archivo.

Si tu app es de otro lenguaje, la idea es la misma: una etapa con las herramientas para compilar o instalar, y otra con lo mínimo para correr. Algunas pistas:

- **Go o Rust:** compila un binario estático y córrelo en `gcr.io/distroless/static-debian13:nonroot`, como el día 4.
- **Python:** instala las dependencias con `pip install --target` en una etapa con `python:3.15-slim` y cópialas a la siguiente. Si la imagen final no es distroless, crea un usuario con `useradd` y cámbiate a él con `USER`.
- **Java:** compila con la imagen de Maven o Gradle y corre el `.jar` en una imagen que traiga solo el JRE.

**3. Agrega el `.dockerignore`**

```bash
printf 'node_modules\n.git\nDockerfile\n.dockerignore\n*.md\n' > .dockerignore
```

`node_modules` va en la lista porque las dependencias se instalan dentro de la imagen. Si copiaras las de tu computador, podrían ser de otro sistema operativo. Ajusta la lista a tu lenguaje: por ejemplo `__pycache__` y `.venv` en Python, o `target` en Java.

**4. Construye y prueba**

```bash
docker build -t TU_USUARIO/mi-app:v1 .
docker run --rm -p 3000:3000 TU_USUARIO/mi-app:v1
```

En otra terminal, `curl localhost:3000` tiene que responder `Hola desde mi contenedor`. Detén la app con Ctrl+C. Si tu app usa otro puerto, cambia el `3000` en los dos lados de `-p` y en el `EXPOSE`.

Revisa también el usuario, como el día 4:

```bash
docker image inspect -f '{{.Config.User}}' TU_USUARIO/mi-app:v1   # 65532, no vacío ni root
```

**5. Escanea con Trivy**

Usa Trivy como el día 4. En el Codespace del Adviento ya viene instalado. En otro entorno, crea el alias del día 4 y después escanea:

```bash
trivy image --severity CRITICAL TU_USUARIO/mi-app:v1
```

Primero aparece el `Report Summary`, con una fila por cada parte de la imagen. Si todas dicen `0` en la columna `Vulnerabilities`, no hay vulnerabilidades CRITICAL. Si alguna tiene más, abajo viene el detalle: revisa la columna `Fixed Version`. Casi siempre se arregla con una imagen base más nueva o con una versión más nueva de la dependencia.

**6. Publica la imagen y sube tu código**

```bash
docker push TU_USUARIO/mi-app:v1
printf '\n    docker run --rm -p 3000:3000 TU_USUARIO/mi-app:v1\n' >> README.md
git add .
git commit -m "Contenerizar la app"
git push
```

Esa línea en el `README.md` le dice a cualquiera cómo correr tu app. Cambia `TU_USUARIO`, el nombre de la imagen y el puerto por los tuyos.

> [!NOTE]
> Si tu computador es un Mac con Apple Silicon y verificas desde Codespaces o Killercoda, tu imagen tiene que estar publicada también para `amd64`, como en el reto extra del día 5. Si no, no va a poder correr ahí.

## Verifica

Desde el entorno donde tienes el CLI conectado:

```bash
codeanding verify 6 --repo https://github.com/TU_USUARIO/TU_REPO --image TU_USUARIO/mi-app:v1
```

El CLI lee los archivos de tu repo en GitHub, baja tu imagen de Docker Hub, la corre un momento para probar el puerto del `EXPOSE` y la escanea con Trivy. La primera vez tarda uno o dos minutos, porque Trivy descarga su base de vulnerabilidades. En la salida vas a ver qué punto falta y una pista para arreglarlo.

## Comparte

Cuando pase, la plataforma te arma la imagen para LinkedIn. Cuenta qué app contenerizaste y cuánto pesa tu imagen.

Si algo no te funciona, pregunta en el [hilo del día 6](https://github.com/codeanding/adviento-containers/discussions).

Mañana empieza Kubernetes: vas a armar tu primer cluster de 3 nodos.
