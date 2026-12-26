# Día 23: Escalado con HPA y Karpenter

Hoy vas a hacer que tu app agregue Pods sola cuando sube la carga, en tu cluster de `kind` y gratis. Después vamos a ver cómo Karpenter hace lo mismo con los nodos en AWS.

> [!NOTE]
> Este día no necesita AWS, porque todo pasa en `kind`. La parte de Karpenter es para leer.

## El concepto

En un cluster hay dos cosas que escalar, y de cada una se encarga una pieza distinta:

| Qué escala | Quién lo hace | Qué mira |
|---|---|---|
| Los **Pods** de un Deployment | El HorizontalPodAutoscaler (HPA) | El uso de CPU o memoria **comparado con las requests** |
| Los **nodos** del cluster | Karpenter, Cluster Autoscaler o EKS Auto Mode | Los Pods en `Pending` que no caben en ningún nodo |

El HPA le pregunta cada 15 segundos a **metrics-server** cuánta CPU usan los Pods. Si el promedio pasa el objetivo, sube réplicas. Si baja, espera 5 minutos antes de sacarlas, para no estar subiendo y bajando a cada rato.

Ese porcentaje se calcula **sobre la request**. Si un Pod usa 10m de CPU y su request es de 20m, está al 50 %. Por eso un Pod sin `requests` de CPU no se puede escalar por CPU: el HPA no tiene contra qué comparar (lo vimos el día 15).

Las dos piezas se encadenan. El HPA crea Pods, los Pods no caben en los nodos y quedan en `Pending`, y Karpenter crea un nodo nuevo para ellos.

## Manos a la obra

Usa tu cluster de `kind`. Si no tienes uno, créalo con `kind create cluster`.

> [!NOTE]
> En Killercoda todo funciona igual con su cluster, incluido el parche de metrics-server. Para la parte de Karpenter necesitas el repo, así que clónalo con `git clone https://github.com/codeanding/adviento-containers` y entra a la carpeta `adviento-containers`.

**1. metrics-server**

```bash
k apply -f https://github.com/kubernetes-sigs/metrics-server/releases/download/v0.9.1/components.yaml
k -n kube-system patch deployment metrics-server --type=json \
  -p '[{"op":"add","path":"/spec/template/spec/containers/0/args/-","value":"--kubelet-insecure-tls"}]'
k -n kube-system rollout status deploy/metrics-server
```

- El primer comando instala metrics-server, el componente que junta el uso de CPU y memoria de cada nodo y cada Pod.
- `k patch` le agrega el argumento `--kubelet-insecure-tls`. Lo necesitamos porque los kubelets de `kind` usan certificados que metrics-server no puede validar. Sirve para practicar, pero en un cluster real no se usa.
- `k rollout status` espera a que metrics-server quede listo con el cambio.

Espera un minuto y prueba `k top nodes`. En la salida vas a ver cuánta CPU y memoria usa cada nodo. Si todavía no muestra datos, espera un poco más.

**2. La app, con requests de CPU**

```bash
k create deployment web --image=TU_USUARIO/adviento-app:v1 --port=8080
k set resources deployment web --requests=cpu=20m,memory=32Mi --limits=cpu=200m,memory=64Mi
k expose deployment web --port=80 --target-port=8080
```

- Creamos un Deployment `web` con tu imagen. Si no la tienes, usa la imagen de respaldo `ghcr.io/codeanding/adviento-app:v1`.
- `k set resources` le pone una request de 20m de CPU, una cantidad chica a propósito, para que con poca carga el porcentaje suba rápido. El límite de 200m deja que cada Pod use hasta 10 veces su request.
- `k expose` crea un Service `web` en el puerto 80, para poder mandarle tráfico.

**3. El HPA, al estilo CKA**

```bash
k autoscale deployment web --cpu=50% --min=1 --max=5
k get hpa web
```

- `k autoscale` crea un HPA para `web` que busca mantener la CPU en 50 % de la request, con un mínimo de 1 réplica y un máximo de 5.
- En kubectl 1.37 el flag es `--cpu=50%`. El antiguo `--cpu-percent` todavía funciona, pero muestra un aviso de que está deprecado.
- En la salida de `k get hpa web`, la columna `TARGETS` puede decir `cpu: <unknown>/50%` durante el primer minuto, mientras metrics-server junta datos. Después cambia a un porcentaje.

Mira también el YAML que se generó con `k get hpa web -o yaml`. Usa la API `autoscaling/v2`.

**4. Carga**

En una terminal, mira el HPA:

```bash
k get hpa web -w
```

En otra, genera tráfico:

```bash
k run carga --image=busybox:1.38 --restart=Never -- /bin/sh -c "while true; do wget -q -O- http://web >/dev/null; done"
```

Este Pod le pide la página a `web` una y otra vez, sin pausa. En menos de un minuto, la CPU pasa de 50 % y las réplicas suben hasta 5. Después corta la carga y mira cuánto tarda en bajar:

```bash
k delete pod carga
k describe hpa web    # en Events vas a ver cada "New size"
```

En los eventos vas a ver `New size` cada vez que el HPA cambió las réplicas, con el motivo. Puede que al principio aparezcan también unas advertencias `FailedGetResourceMetric`, del minuto en que metrics-server todavía no tenía datos. Las réplicas van a bajar a 1 unos 5 minutos después de cortar la carga.

**Verifica:**

```bash
codeanding verify 23
```

## Karpenter, para leer

En `kind` los nodos son containers fijos, y no hay a quién pedirle uno nuevo. En AWS sí lo hay, y de eso se encarga **Karpenter**.

Karpenter no usa grupos de nodos con un tipo de instancia fijo. Mira los Pods en `Pending`, suma lo que piden y crea **la instancia que mejor les sirve**, de cualquiera de los tipos que le permitas. Con la **consolidación** hace lo contrario: si los Pods caben en menos nodos, los mueve y apaga los que sobran.

Se configura con dos recursos. Un **NodePool** dice qué nodos puede crear y con qué límites, y un **EC2NodeClass** dice cómo crearlos: qué AMI, qué subnets y qué security groups usar. **EKS Auto Mode**, que vimos el día 22, es Karpenter administrado por AWS, con NodePools ya creados.

Lee [`nodepool.yaml`](nodepool.yaml) con sus comentarios. Fíjate en `limits.cpu`, que es tu tope de gasto, y en `consolidationPolicy`.

¿Quieres comprobar que ese YAML es válido sin tener AWS? Instala solo los CRDs de Karpenter v1.15.3 en `kind` y pídele al API server que lo valide:

```bash
for crd in karpenter.sh_nodepools.yaml karpenter.k8s.aws_ec2nodeclasses.yaml; do
  k apply --server-side -f https://raw.githubusercontent.com/aws/karpenter-provider-aws/v1.15.3/pkg/apis/crds/$crd
done
k apply --dry-run=server -f dias/23-escalado/nodepool.yaml
k explain nodepool.spec.disruption
```

- El `for` instala las dos definiciones (CRDs), la de `NodePool` y la de `EC2NodeClass`, directo desde el repo de Karpenter. `--server-side` usa *server-side apply*, en el que el API server calcula los cambios. Es el mismo modo que usa Helm 4, y mañana lo vamos a ver.
- `--dry-run=server` le pide al API server que valide el YAML sin guardarlo. La salida dice `created (server dry run)` para los dos objetos.
- `k explain nodepool.spec.disruption` muestra la documentación del campo, que ahora tu cluster conoce.

Nadie va a crear nodos, porque no hay un controlador de Karpenter corriendo, pero el API server ya entiende qué es un NodePool. Eso es un CRD, y mañana vas a crear el tuyo.

## Reto extra: controla cómo escala

El HPA por defecto sube muy rápido y baja muy lento. Para tu app quieres lo contrario:

1. Que suba **como máximo 1 Pod cada 20 segundos**.
2. Que, al terminar la carga, espere **como máximo 45 segundos** antes de bajar (en vez de 5 minutos), y que pueda volver a 1 réplica de una sola vez.
3. Que **al subir** ignore variaciones de menos de 5 % alrededor del objetivo.

Pistas:
- No hay flags de `k autoscale` para esto. Mira `k explain hpa.spec.behavior` y sus campos, incluida la tolerancia, que en 1.37 se configura en cada HPA.
- Repite la carga y revisa los eventos: las réplicas tienen que subir de a una (2, 3, 4…). Verifica cuando haya llegado a 3 o más.
- Aunque la espera sea de 30 segundos, el HPA va a tardar un poco más en bajar, porque metrics-server también se demora en notar que la carga terminó.

> [!IMPORTANT]
> Para verificar este reto necesitas el CLI en la versión 0.3.11 o más nueva. Actualízalo con el mismo comando con el que lo instalaste, `curl -fsSL https://adviento.codeanding.com/instalar | sh`, y revisa con `codeanding version`. Si te quedas en una versión anterior, el CLI te va a pedir que actualices.

```bash
codeanding verify 23 --extra
```

## Borra todo

```bash
k delete deployment web && k delete service web && k delete hpa web
```

Si instalaste los CRDs de Karpenter, bórralos con `k delete crd nodepools.karpenter.sh ec2nodeclasses.karpenter.k8s.aws`.

## Para seguir aprendiendo

- [HorizontalPodAutoscaler](https://kubernetes.io/docs/tasks/run-application/horizontal-pod-autoscale/)
- [Karpenter: NodePools](https://karpenter.sh/docs/concepts/nodepools/)
