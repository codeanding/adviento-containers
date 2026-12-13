# Día 13: Reto del fin de semana: desplegar tu app en Kubernetes

Hoy la app que contenerizaste el día 6 sale de Docker y entra a tu cluster. Es el reto que junta todo lo de la semana (Deployment, Service, recursos, ConfigMap y NetworkPolicy), y además vas a conocer dos cosas nuevas: las probes y `runAsNonRoot`.

## Antes de empezar

Vas a necesitar una imagen publicada en un registro público, porque hoy el cluster la tiene que descargar por su cuenta.

- Si hiciste el día 6, usa la imagen que publicaste ese día, con su tag.
- Si no lo hiciste, usa `TU_USUARIO/adviento-app:v1`, la imagen del día 5, o la imagen de respaldo `ghcr.io/codeanding/adviento-app:v1`. Las dos escuchan en el puerto `8080` y responden en `/healthz` cuando la app está bien.

Guarda tus manifiestos en una carpeta `k8s/` del mismo repo del día 6. Así quedan junto a tu app y los puedes compartir cuando termines.

## Lo nuevo de hoy

**Probes.** Kubernetes no sabe si tu app funciona, solo sabe si el proceso sigue vivo. Las probes son preguntas que el kubelet le hace a tu contenedor cada cierto tiempo, por ejemplo una petición HTTP a `/healthz` o un intento de conexión al puerto.

- La **readinessProbe** responde a la pregunta "¿ya puede recibir tráfico?". Mientras no pase, el Pod no aparece detrás del Service.
- La **livenessProbe** responde a "¿sigue funcionando?". Si falla varias veces seguidas, el kubelet reinicia el contenedor.

**`runAsNonRoot`.** El día 4 vimos que un contenedor no debería correr como `root`. Con `runAsNonRoot: true` en el `securityContext`, Kubernetes revisa el usuario antes de arrancar el contenedor y se niega a hacerlo si es `root`. Para revisarlo necesita un UID numérico, como el `65532` de distroless.

## El reto

Aplica tus manifiestos en tu cluster `adviento` y cumple estos 10 requisitos:

| | Requisito | Lo vimos el |
|---|---|---|
| 1 | Todo vive en un namespace **`mi-app`** | día 12 |
| 2 | Un Deployment **`mi-app`** con **3 réplicas** listas, que declara el **`containerPort`** de tu app | días 8 y 9 |
| 3 | La imagen viene de un registro público como **Docker Hub**, con un tag explícito (no `latest`) | días 5 y 6 |
| 4 | Corre como no root: **`runAsNonRoot: true`** en el Pod o en el contenedor | hoy |
| 5 | **Requests y limits** de CPU y memoria | día 12 |
| 6 | Una **readinessProbe** y una **livenessProbe** | hoy |
| 7 | Al menos una variable de entorno sale de un **ConfigMap** | día 11 |
| 8 | Un Service **`mi-app`** de tipo ClusterIP en el puerto 80, con los 3 Pods detrás | día 10 |
| 9 | Una **NetworkPolicy** que deje entrar tráfico solo al puerto de tu app, desde cualquier namespace | día 10 |
| 10 | Ningún Pod se reinició (`RESTARTS` en 0) | día 8 |

## Cómo armarlo

No hace falta escribir el YAML desde cero. Igual que en los días anteriores, puedes generar la base con `--dry-run=client -o yaml` y guardarla en archivos dentro de `k8s/`:

```bash
mkdir -p k8s
k create ns mi-app --dry-run=client -o yaml > k8s/00-namespace.yaml
k create configmap mi-app-config -n mi-app --from-literal=APP_VERSION=v13 --dry-run=client -o yaml > k8s/configmap.yaml
k create deployment mi-app -n mi-app --image=TU_USUARIO/TU_IMAGEN:TU_TAG --replicas=3 --port=8080 --dry-run=client -o yaml > k8s/deployment.yaml
k create service clusterip mi-app -n mi-app --tcp=80:8080 --dry-run=client -o yaml > k8s/service.yaml
```

- El namespace va en un archivo que empieza con `00-` porque `k apply -f k8s/` lee los archivos en orden alfabético, y el namespace tiene que existir antes que lo demás.
- `--port=8080` en `create deployment` es lo que escribe el `containerPort`. Si tu app escucha en otro puerto, cámbialo aquí y en el Service.
- `create service clusterip --tcp=80:8080` crea un Service que recibe en el puerto 80 y envía al 8080 del Pod. Su selector es `app: mi-app`, el mismo label que `create deployment` le pone a los Pods.

Después completa `deployment.yaml` a mano con lo que falta: `securityContext`, `resources`, las dos probes, `envFrom` con tu ConfigMap e `imagePullPolicy: Always` (más abajo te contamos por qué). Para ver dónde va cada campo, usa `k explain`, por ejemplo `k explain deploy.spec.template.spec.containers.readinessProbe`. La NetworkPolicy la escribes en otro archivo, igual que el día 10.

Cuando tengas todo, aplica la carpeta completa y revisa:

```bash
k apply -f k8s/
k get all -n mi-app
```

Para probar la app desde tu máquina:

```bash
k port-forward -n mi-app svc/mi-app 8080:80
curl localhost:8080
```

### Pistas

- Si tu app no tiene un endpoint de salud, usa una probe `tcpSocket` al puerto.
- `runAsNonRoot` necesita saber el UID. Si tu Dockerfile dice `USER appuser` (con nombre), el Pod queda en `CreateContainerConfigError`. Usa un UID numérico en el `USER`, o agrega `runAsUser` en el manifiesto.
- Si alguna vez cargaste tu imagen con `kind load`, el cluster ya la tiene con ese tag y, por defecto, no la vuelve a descargar. Con `imagePullPolicy: Always` el cluster siempre la descarga del registro, que es lo que revisa la verificación.
- La verificación prueba la app desde un Pod sin labels en el namespace `default`. Por eso la NetworkPolicy no debe limitar el origen, solo el puerto, y ese puerto tiene que ser el mismo `containerPort` del Deployment.
- Si tu app necesita una base de datos, basta con que responda algo, igual que el día 6.
- Si un Pod queda en `ErrImagePull`, revisa que el repositorio de Docker Hub sea público y que el tag exista.

## Verifica

```bash
codeanding verify 13 --repo https://github.com/TU_USUARIO/TU_REPO
```

El CLI revisa lo que corre en tu cluster y te dice qué requisito falta y por qué. Si acabas de aplicar un cambio y falla la regla de que la app responde, espera unos segundos a que terminen de arrancar los Pods nuevos y vuelve a intentar.

## Comparte

Cuando pase, la plataforma te arma la imagen para LinkedIn. Cuéntanos qué te costó más: ¿las probes, la NetworkPolicy o el usuario no root?

¿Te trabaste? Pregunta en el [hilo del día 13](https://github.com/codeanding/adviento-containers/discussions).
