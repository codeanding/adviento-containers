# Día 0: Prepara tu entorno

Hoy dejas todo listo para los próximos 24 días. Son 4 pasos y te toman unos 15 minutos.

## 1. Abre tu entorno

Te recomendamos Codespaces, porque abre todo listo en tu navegador. También puedes trabajar en tu computador o en Killercoda.

<!-- tabs -->
#### Codespaces

[![Open in GitHub Codespaces](https://github.com/codespaces/badge.svg)](https://codespaces.new/codeanding/adviento-containers)

Haz clic en el botón y espera unos 2 minutos. El Codespace trae el repo del Adviento, Docker, `kind`, `kubectl` (también como `k`, el atajo que usan los ejercicios) y el CLI `codeanding`. Cuando veas la terminal, sigue con el paso 2.

> [!TIP]
> Tu cuenta de GitHub te da unas 60 horas gratis al mes. Usa el mismo Codespace todo el mes (lo encuentras en [github.com/codespaces](https://github.com/codespaces)) y detenlo cuando termines cada día.

#### Tu computador

1. Instala **Docker Desktop** ([docs.docker.com](https://docs.docker.com/get-started/get-docker/)) u **OrbStack** en macOS ([orbstack.dev](https://orbstack.dev)). En Windows, trabaja en WSL2 con la integración de Docker Desktop activada y sigue los pasos de Linux.
2. Instala **kind v0.33.0** ([guía](https://kind.sigs.k8s.io/docs/user/quick-start/#installation)) y **kubectl v1.37** ([guía](https://kubernetes.io/docs/tasks/tools/)).
3. Clona el repo del Adviento. Lo vas a usar desde el día 3, cuando los ejercicios empiezan a usar archivos que están ahí:

```bash
git clone https://github.com/codeanding/adviento-containers.git
cd adviento-containers
```

4. Crea el alias `k`. Es un atajo de `kubectl` que usan todos los ejercicios, y no viene con la instalación:

```bash
echo 'alias k=kubectl' >> ~/.zshrc
source ~/.zshrc
```

En Linux, usa `~/.bashrc` en lugar de `~/.zshrc`.

> [!IMPORTANT]
> Revisa que la salida de `kubectl version --client` muestre `v1.37`. Docker Desktop y OrbStack traen su propio `kubectl`, a veces más antiguo, y puede ser el que se esté usando (lo ves con `which kubectl`).

#### Killercoda

1. Entra a [killercoda.com/playgrounds/scenario/kubernetes](https://killercoda.com/playgrounds/scenario/kubernetes) con tu cuenta de GitHub o Google. Ya trae Docker y un cluster de 2 nodos.
2. Crea el alias `k`, un atajo de `kubectl` que usan todos los ejercicios:

```bash
alias k=kubectl
```

> [!WARNING]
> La sesión dura 60 minutos y se borra, así que cada día vas a repetir el alias y el paso 2. Guarda tu comando de `codeanding login` para reusarlo. Los días que usen archivos del repo te van a decir cómo clonarlo.
<!-- /tabs -->

## 2. Instala y conecta el CLI

Con el CLI `codeanding` verificas cada día y tu avance queda guardado en tu camino. En Codespaces ya viene instalado. En tu computador o en Killercoda, instálalo con:

```bash
curl -fsSL https://adviento.codeanding.com/instalar | sh
```

Después conéctalo con tu cuenta: entra a [adviento.codeanding.com](https://adviento.codeanding.com), abre el menú de tu avatar, genera tu token y pega en tu terminal el comando que aparece. Se ve así:

```bash
codeanding login cda_...
```

## 3. Crea tu cluster

<!-- tabs -->
#### Codespaces o tu computador

En tu computador, Docker Desktop u OrbStack tiene que estar abierto. La primera vez tarda un par de minutos, porque descarga la imagen de Kubernetes.

```bash
kind create cluster --wait 2m
k get nodes
```

`--wait 2m` espera a que el cluster esté listo antes de devolverte la terminal. Tienes que ver tu nodo en `Ready`:

```
NAME                 STATUS   ROLES           AGE   VERSION
kind-control-plane   Ready    control-plane   40s   v1.37.0
```

Si la salida de `kind create cluster` muestra que el cluster ya existe, usa ese mismo y asegúrate de estar apuntando a él con `kubectl config use-context kind-kind`. Así tus comandos nunca van a otro cluster, por ejemplo uno del trabajo.

#### Killercoda

El cluster ya viene creado:

```bash
k get nodes
```

Tienes que ver `controlplane` y `node01` en `Ready`.
<!-- /tabs -->

`k get nodes` lista los nodos del cluster, que son las máquinas donde van a correr tus contenedores. En tu computador o en Killercoda, si la salida es `command not found: k`, vuelve a crear el alias del paso 1.

## 4. Verifica

```bash
codeanding verify 0
```

El CLI revisa Docker, la versión de `kubectl` y tu cluster. Si algo falla, en la salida vas a ver qué corregir.

## Cada día, antes de empezar

Cada día a medianoche, hora de Chile, llega la carpeta del día al repo. Antes de empezar, entra a la carpeta del repo y tráela con:

```bash
git pull
```

En Codespaces ya estás en esa carpeta. En Killercoda no hace falta, porque el repo se clona el mismo día que se usa.

## Opcional: cuenta de Docker Hub

Sin cuenta, Docker Hub limita las descargas, y en Codespaces o Killercoda la IP se comparte. Si quieres evitarlo, crea una cuenta gratis en [hub.docker.com](https://hub.docker.com/signup) e inicia sesión con `docker login`. La vas a necesitar de todas formas el día 5.

## ¿Y ahora?

- El martes 1 de diciembre se abre el **Día 1: qué es un contenedor**.
- Si algo falló, cuéntalo en el [hilo del Día 0](https://github.com/codeanding/adviento-containers/discussions/1).
- Comparte que estás dentro con `#AdvientoContainers`.

## Para seguir aprendiendo

- [Quick start de kind](https://kind.sigs.k8s.io/docs/user/quick-start/)
- [kubectl Quick Reference](https://kubernetes.io/docs/reference/kubectl/quick-reference/)
