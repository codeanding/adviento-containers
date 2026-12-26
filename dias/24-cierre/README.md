# Día 24: Cierre: qué usar, Helm 4, Kustomize y el camino a la CKA

Hoy vas a decidir dónde correr un contenedor en AWS, vas a empaquetar tu app con Helm 4, la vas a adaptar a producción con Kustomize y vamos a ver qué te falta para la CKA.

## El concepto

### Dónde corro mi contenedor en AWS

| Tu caso | Usa | Lo que pagas con cero tráfico |
|---|---|---|
| Código que reacciona a un evento (un archivo que llega, un mensaje, una API chica) y termina en minutos | **Lambda**, que también acepta imágenes de contenedor de hasta 10 GB | Nada |
| "Tengo una imagen web y quiero una URL con HTTPS" | **ECS Express Mode** (día 21) | El ALB y al menos una task |
| Varios servicios, con control de la red y los despliegues, sin Kubernetes | **ECS en Fargate** (día 21) | Las tasks que dejes corriendo |
| Tu equipo ya usa Kubernetes, quieres Helm, Argo CD u operators, o portabilidad | **EKS**, con **Auto Mode** si no quieres cuidar nodos (día 22) | USD 0,10 por hora del control plane, más los nodos |

Si ves un tutorial con **App Runner**, ojo: ya no acepta clientes nuevos y AWS recomienda pasar a ECS Express Mode.

### Helm y Kustomize

Los dos resuelven el mismo problema: no tener que copiar y pegar el mismo YAML para cada entorno.

**Helm** empaqueta tu app en un **chart**, que son plantillas de YAML más un archivo `values.yaml` con los valores que se pueden cambiar. Cada `helm install` o `helm upgrade` crea una **revisión**, y puedes volver a cualquiera con `helm rollback`.

**Kustomize** no usa plantillas. Partes de YAML normal, que se llama la **base**, y le aplicas cambios por entorno, que se llaman **overlays**. Viene incluido en `kubectl`, con `kubectl apply -k`.

**Helm 4** salió en noviembre de 2025. Lo que más se nota es que aplica los cambios con **server-side apply** por defecto, y que `--wait` espera de verdad a que los recursos estén listos. Helm 3 solo recibe parches de seguridad hasta el 10 de febrero de 2027.

## Manos a la obra

> [!NOTE]
> En Killercoda no tienes el repo, así que primero clónalo con `git clone https://github.com/codeanding/adviento-containers` y entra a la carpeta `adviento-containers`.

**1. Tu app como chart de Helm 4**

```bash
helm version --short          # v4.3.2 en el Codespace
cd dias/24-cierre
helm create adviento
```

- `helm version --short` muestra tu versión de Helm. En tu computador, instala la v4.3.2 si no la tienes.
- `helm create adviento` crea un chart de ejemplo en la carpeta `adviento`, con plantillas para un Deployment, un Service y otros recursos, y su `values.yaml`.

Abre `valores.yaml`, cambia `TU_USUARIO` por tu usuario (o usa `ghcr.io/codeanding/adviento-app` si no tienes tu imagen), y compáralo con `adviento/values.yaml`. Fíjate en que solo pisas los valores que cambian: la imagen, el puerto y las probes.

```bash
helm lint ./adviento -f valores.yaml
helm install mi-app ./adviento -f valores.yaml --wait
k get deploy,svc -l app.kubernetes.io/instance=mi-app
```

- `helm lint` revisa que el chart esté bien escrito con tus valores. La salida termina en `1 chart(s) linted, 0 chart(s) failed`.
- `helm install mi-app` instala el chart con el nombre de release `mi-app`, usando tus valores con `-f`. `--wait` espera a que los Pods estén listos.
- Helm les pone a los recursos el label `app.kubernetes.io/instance=mi-app`, y con `-l` lo usamos para ver el Deployment y el Service que creó.

Sube a 3 réplicas y mira las revisiones:

```bash
helm upgrade mi-app ./adviento -f valores.yaml --set replicaCount=3 --wait
helm history mi-app
helm get values mi-app
```

- `helm upgrade` aplica el chart de nuevo. `--set replicaCount=3` cambia un solo valor sin tocar el archivo.
- `helm history` muestra las dos revisiones: la 1, de la instalación, queda como `superseded`, y la 2, del upgrade, como `deployed`.
- `helm get values` muestra los valores que pusiste tú, incluido el `replicaCount: 3`.

¿Cómo sabes que fue Helm 4? Mira quién escribió el Deployment y cómo lo hizo:

```bash
k get deploy mi-app-adviento -o jsonpath='{range .metadata.managedFields[*]}{.manager} {.operation}{"\n"}{end}'
```

Kubernetes guarda en `managedFields` qué programa cambió cada parte de un objeto, y con qué operación. En la salida vas a ver `helm Apply`, que es server-side apply. Con Helm 3 verías `helm Update`.

**2. La misma app con Kustomize**

En [`kustomize/base/`](kustomize/base/) hay un Deployment y un Service. La imagen tiene un nombre lógico, `adviento-app`, que cada overlay reemplaza por la imagen real. Crea `kustomize/overlays/prod/kustomization.yaml`:

```yaml
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
namespace: prod
resources:
- ../../base
replicas:
- name: web
  count: 3
images:
- name: adviento-app
  newName: TU_USUARIO/adviento-app
  newTag: v1
```

- `namespace: prod` pone todos los recursos en el namespace `prod`.
- `resources` dice de dónde parte, en este caso la base.
- `replicas` cambia las réplicas del Deployment `web` a 3.
- `images` reemplaza la imagen `adviento-app` por la tuya, con el tag `v1`.

Agrega tú una etiqueta `env: prod` a todos los recursos, sin tocar los selectors (pista: el campo `labels`). Mira el resultado antes de aplicarlo:

```bash
k kustomize kustomize/overlays/prod
k create namespace prod
k apply -k kustomize/overlays/prod
k -n prod get deploy web --show-labels
```

- `k kustomize` muestra el YAML final que arma Kustomize, sin aplicarlo. Revisa que tenga `env: prod` y que los `selector` sigan diciendo solo `app: web`.
- `k apply -k` aplica ese resultado. `-k` es la forma de decirle a `kubectl` que use Kustomize.
- `--show-labels` muestra los labels del Deployment, y ahí tiene que aparecer `env=prod`.

La base no cambió. Un overlay `dev` podría usar la misma base con 1 réplica. Y `k version --client` te dice qué versión de Kustomize trae tu kubectl.

**3. Lo que viene: la CKA**

Es un examen práctico de 2 horas, en una terminal con clusters reales. Así se reparte, y estos son los días del adviento donde viste cada parte:

| Dominio | Peso | Días |
|---|---|---|
| Troubleshooting | 30 % | 19, 20 y 23 |
| Cluster Architecture, Installation & Configuration | 25 % | 2, 7, 18 y 24 (Helm, Kustomize, CRDs y operators) |
| Services & Networking | 20 % | 10 y 17 |
| Workloads & Scheduling | 15 % | 8, 9, 11, 12, 14, 15 y 23 |
| Storage | 10 % | 16 |

Lo que el adviento no cubrió y la CKA sí: instalar y actualizar un cluster con `kubeadm`, y un control plane en alta disponibilidad. Para practicar, tienes los escenarios gratis de CKA en Killercoda y las dos sesiones de killer.sh que vienen con el examen.

> [!IMPORTANT]
> Para verificar el día de hoy necesitas el CLI en la versión 0.3.11 o más nueva. Actualízalo con el mismo comando con el que lo instalaste, `curl -fsSL https://adviento.codeanding.com/instalar | sh`, y revisa con `codeanding version`. Si te quedas en una versión anterior, el CLI te va a pedir que actualices.

**Verifica:**

```bash
codeanding verify 24
```

## Reto extra: tu propio CRD y un operator de juguete

Un **operator** es un controlador que entiende un recurso nuevo. Tú declaras qué quieres, y el operator hace que el cluster quede así una y otra vez. Es el mismo bucle de reconciliación que usa un Deployment.

Crea, en el namespace `default`:

1. Un CRD para un recurso `Saludo` del grupo `adviento.codeanding.com`, versión `v1`. Su `spec` tiene `mensaje` (texto) y `replicas` (entero de 1 a 5). El **API server** tiene que rechazar un `Saludo` con 9 réplicas.
2. Un `Saludo` llamado `hola`.
3. Un controlador, que puede ser un script de bash con `kubectl` en un bucle, que por cada `Saludo`:
   - mantenga un Deployment `saludo-<nombre>` con tu imagen, esas réplicas y el mensaje en la variable `APP_VERSION`;
   - si alguien borra el Deployment, lo vuelva a crear;
   - escriba en el `status` del `Saludo`, en el campo `listas`, cuántas réplicas están listas.
4. Que al borrar el `Saludo` se borre también su Deployment, **sin que el controlador haga nada**.

Pistas:
- Para la validación, usa `openAPIV3Schema`. `kubectl explain` también funciona con tu CRD.
- Para el status, busca el subrecurso `status` y el flag `--subresource` de `kubectl patch`.
- Para el punto 4, mira `ownerReferences`. El garbage collector hace el resto.
- Bonus: `additionalPrinterColumns`, para que `k get saludos` muestre algo útil.

Deja el controlador corriendo mientras verificas:

```bash
codeanding verify 24 --extra
```

Si además agregas `--active`, la verificación cambia las réplicas del `Saludo` y borra su Deployment para comprobar que tu controlador reacciona, y después deja todo como estaba.

## Borra todo

```bash
helm uninstall mi-app
k delete namespace prod
```

Y como el adviento terminó: `kind delete cluster`, y **borra o detén tu Codespace** para no gastar horas.

## Gracias

24 días. Partiste por un proceso con límites y terminaste con Helm, operators y containers en AWS. Si completaste 18 días, la insignia es tuya. Cuenta en LinkedIn qué fue lo que más te costó, con `#AdvientoContainers`.

## Para seguir aprendiendo

- [Helm 4](https://helm.sh/docs/)
- [Extender Kubernetes con CRDs](https://kubernetes.io/docs/tasks/extend-kubernetes/custom-resources/custom-resource-definitions/)
