# Día 23: Escalado con HPA y Karpenter

**Hoy:** haces que tu app agregue Pods sola cuando sube la carga, en tu cluster de `kind` y gratis. Después ves cómo Karpenter hace lo mismo con los nodos en AWS.

> [!NOTE]
> Este día no necesita AWS: todo pasa en `kind`. Karpenter es para leer.

## El concepto

Hay dos cosas que escalar, y las hacen piezas distintas:

| Qué escala | Quién lo hace | Mira |
|---|---|---|
| **Pods** de un Deployment | HorizontalPodAutoscaler (HPA) | El uso de CPU o memoria **frente a las requests** |
| **Nodos** del cluster | Karpenter, Cluster Autoscaler o EKS Auto Mode | Pods en `Pending` que no caben en ningún nodo |

- El HPA pregunta cada 15 segundos a **metrics-server** cuánta CPU usan los Pods. Si el promedio pasa el objetivo, sube réplicas. Si baja, espera 5 minutos y recién ahí las saca, para no subir y bajar a cada rato.
- El porcentaje es **sobre la request**. Un Pod sin `requests` de CPU no se puede escalar por CPU: el HPA no tiene contra qué comparar (día 15).
- Las dos piezas se encadenan: el HPA crea Pods, los Pods no caben, quedan en `Pending`, y Karpenter crea un nodo para ellos.

## Manos a la obra

Usa tu cluster de `kind`. Si no tienes uno: `kind create cluster`.

**1. metrics-server**

```bash
k apply -f https://github.com/kubernetes-sigs/metrics-server/releases/download/v0.9.1/components.yaml
k -n kube-system patch deployment metrics-server --type=json \
  -p '[{"op":"add","path":"/spec/template/spec/containers/0/args/-","value":"--kubelet-insecure-tls"}]'
k -n kube-system rollout status deploy/metrics-server
```

El flag `--kubelet-insecure-tls` es porque los kubelets de `kind` usan certificados que metrics-server no puede validar. Sirve para practicar. En un cluster real no se usa.

Espera un minuto y prueba `k top nodes`.

**2. La app, con requests de CPU**

```bash
k create deployment web --image=TU_USUARIO/adviento-app:v1 --port=8080
k set resources deployment web --requests=cpu=20m,memory=32Mi --limits=cpu=200m,memory=64Mi
k expose deployment web --port=80 --target-port=8080
```

**3. El HPA, al estilo CKA**

```bash
k autoscale deployment web --cpu=50% --min=1 --max=5
k get hpa web
```

En kubectl 1.37 el flag es `--cpu=50%`. El viejo `--cpu-percent` todavía funciona, pero avisa que está deprecado. Mira el YAML que generó (`k get hpa web -o yaml`): es `autoscaling/v2`.

**4. Carga**

En una terminal, mira el HPA:

```bash
k get hpa web -w
```

En otra, genera tráfico:

```bash
k run carga --image=busybox:1.38 --restart=Never -- /bin/sh -c "while true; do wget -q -O- http://web >/dev/null; done"
```

En menos de un minuto el uso pasa de 50 % y las réplicas suben hasta 5. Después corta la carga y mira cuánto tarda en bajar:

```bash
k delete pod carga
k describe hpa web    # en Events vas a ver cada "New size"
```

**Verifica:**

```bash
codeanding verify 23
```

## Karpenter, para leer

En `kind` los nodos son containers fijos: no hay a quién pedirle uno nuevo. En AWS sí, y de eso se encarga **Karpenter**.

- No usa grupos de nodos con un tipo de instancia fijo. Mira los Pods en `Pending`, suma lo que piden y crea **la instancia que mejor les sirve**, de cualquier tipo que le permitas.
- Con la **consolidación** hace lo contrario: si los Pods caben en menos nodos, los mueve y apaga lo que sobra.
- Se configura con dos recursos: un **NodePool** (qué nodos puede crear y con qué límites) y un **EC2NodeClass** (cómo: AMI, subnets, security groups).
- **EKS Auto Mode** (día 22) es Karpenter administrado por AWS, con NodePools ya creados.

Lee [`nodepool.yaml`](nodepool.yaml) con los comentarios. Fíjate en `limits.cpu` (tu tope de gasto) y en `consolidationPolicy`.

¿Quieres comprobar que ese YAML es válido sin tener AWS? Instala solo los CRDs de Karpenter v1.15.3 en `kind` y pídele al API server que lo valide:

```bash
for crd in karpenter.sh_nodepools.yaml karpenter.k8s.aws_ec2nodeclasses.yaml; do
  k apply --server-side -f https://raw.githubusercontent.com/aws/karpenter-provider-aws/v1.15.3/pkg/apis/crds/$crd
done
k apply --dry-run=server -f dias/23-escalado/nodepool.yaml
k explain nodepool.spec.disruption
```

Nadie va a crear nodos, porque no hay un controlador de Karpenter corriendo. Pero el API server ya entiende qué es un NodePool. Eso es un CRD, y mañana creas el tuyo.

## Reto extra: controla cómo escala

El HPA por defecto sube muy rápido y baja muy lento. Para tu app quieres lo contrario:

1. Que suba **como máximo 1 Pod cada 20 segundos**.
2. Que, al terminar la carga, vuelva a 1 réplica **en menos de un minuto**.
3. Que **al subir** ignore variaciones de menos de 5 % alrededor del objetivo.

Pistas: no hay flags de `k autoscale` para esto. Mira `k explain hpa.spec.behavior` y sus campos, incluida la tolerancia, que en 1.37 se configura por HPA. Repite la carga y revisa los eventos: las réplicas tienen que subir de a una.

```bash
codeanding verify 23 --extra
```

## Borra todo

```bash
k delete deployment web && k delete service web && k delete hpa web
```

Si instalaste los CRDs de Karpenter: `k delete crd nodepools.karpenter.sh ec2nodeclasses.karpenter.k8s.aws`.

## Para seguir aprendiendo

- [HorizontalPodAutoscaler](https://kubernetes.io/docs/tasks/run-application/horizontal-pod-autoscale/)
- [Karpenter: NodePools](https://karpenter.sh/docs/concepts/nodepools/)
