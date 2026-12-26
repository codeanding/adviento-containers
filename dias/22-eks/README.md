# Día 22: EKS y EKS Auto Mode

Hoy vamos a ver qué te da EKS, qué le agrega Auto Mode y cuándo vale la pena frente a ECS. Vas a crear un cluster con Auto Mode en el emulador y, si quieres, puedes seguir la demo en AWS real.

> [!WARNING]
> Este día es opcional. EKS **no es gratis**, así que el camino B es una demo para leer. Síguela solo si tienes créditos y te comprometes a borrar el cluster el mismo día.

## El concepto

**EKS** es Kubernetes con el control plane administrado: AWS corre y actualiza el API server, etcd y el scheduler, en alta disponibilidad. Es el mismo Kubernetes de `kind`, con los mismos YAML y el mismo `kubectl`.

Lo que cambia es **quién pone los nodos**:

| Opción | Quién administra los nodos |
|---|---|
| Managed node groups | Tú eliges el tipo de instancia y cuántas. AWS ayuda con las actualizaciones. |
| Fargate | No hay nodos: cada Pod corre en su propia micro VM. Sin DaemonSets. |
| **Auto Mode** | AWS crea y borra los nodos según tus Pods. También maneja el almacenamiento EBS, los balanceadores y la red. |

**Auto Mode** trae Karpenter administrado por debajo, que vamos a ver mañana. Un cluster recién creado tiene **cero nodos**. Cuando aparece un Pod en `Pending`, Auto Mode crea un nodo que le sirva, y cuando el nodo sobra, lo borra.

¿Cuándo vale la pena cada uno?

- **ECS**, si solo quieres correr contenedores en AWS y tu equipo no usa Kubernetes. Es más simple, y el control plane no cuesta.
- **EKS**, si ya usas Kubernetes, quieres su ecosistema (Helm, Argo CD, operators), necesitas portabilidad o te estás preparando para la CKA.
- **Auto Mode**, si quieres EKS sin cuidar nodos. Pagas un recargo de alrededor de 12 % sobre cada instancia.

## Manos a la obra

<!-- tabs -->
#### Emulador (gratis)

**Camino A: EKS Auto Mode en el emulador**

```bash
source dias/21-ecs-fargate/emulador.sh
CUENTA=$(aws sts get-caller-identity --query Account --output text)
```

Usamos el mismo script del día 21, que deja tu terminal hablando con el emulador. Si es la primera vez, instala el AWS CLI y el emulador, y tarda alrededor de un minuto. La segunda línea guarda el número de cuenta, que en el emulador es `000000000000`.

**1. Una VPC con dos subnets en zonas distintas** (EKS exige al menos dos zonas)

```bash
VPC=$(aws ec2 create-vpc --cidr-block 10.0.0.0/16 --query Vpc.VpcId --output text)
S1=$(aws ec2 create-subnet --vpc-id $VPC --cidr-block 10.0.1.0/24 --availability-zone us-east-2a --query Subnet.SubnetId --output text)
S2=$(aws ec2 create-subnet --vpc-id $VPC --cidr-block 10.0.2.0/24 --availability-zone us-east-2b --query Subnet.SubnetId --output text)
```

- `create-vpc` crea una red privada con el rango de IPs `10.0.0.0/16`, y guarda su ID en `VPC`.
- Las otras dos líneas crean una subnet en cada zona, `us-east-2a` y `us-east-2b`, y guardan sus IDs en `S1` y `S2`. Así, si una zona falla, el cluster sigue funcionando en la otra.

**2. Dos roles: uno para el cluster y otro para los nodos que va a crear Auto Mode**

```bash
aws iam create-role --role-name AdvientoEKSClusterRole --assume-role-policy-document \
  '{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":{"Service":"eks.amazonaws.com"},"Action":["sts:AssumeRole","sts:TagSession"]}]}'
for p in AmazonEKSClusterPolicy AmazonEKSComputePolicy AmazonEKSBlockStoragePolicyV2 AmazonEKSLoadBalancingPolicy AmazonEKSNetworkingPolicy; do
  aws iam attach-role-policy --role-name AdvientoEKSClusterRole --policy-arn arn:aws:iam::aws:policy/$p
done

aws iam create-role --role-name AdvientoEKSNodeRole --assume-role-policy-document \
  '{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":{"Service":"ec2.amazonaws.com"},"Action":"sts:AssumeRole"}]}'
for p in AmazonEKSWorkerNodeMinimalPolicy AmazonEC2ContainerRegistryPullOnly; do
  aws iam attach-role-policy --role-name AdvientoEKSNodeRole --policy-arn arn:aws:iam::aws:policy/$p
done
```

- El primer rol, `AdvientoEKSClusterRole`, lo usa EKS (`eks.amazonaws.com`), y el `for` le agrega cinco políticas administradas, una por una.
- El segundo rol, `AdvientoEKSNodeRole`, lo usan las máquinas EC2 que van a ser nodos. Sus dos políticas les permiten unirse al cluster y bajar imágenes de ECR.

Fíjate en las políticas del cluster: Compute, BlockStorage, LoadBalancing y Networking. Son las cuatro cosas que Auto Mode hace por ti.

**3. El cluster**

Lee `dias/22-eks/cluster-auto-mode.json` antes de usarlo. `computeConfig` activa Auto Mode, y `version` va en **1.37**, porque una versión vieja con soporte extendido cuesta 6 veces más.

```bash
sed -e "s/CUENTA/$CUENTA/g" -e "s/SUBNET1/$S1/" -e "s/SUBNET2/$S2/" dias/22-eks/cluster-auto-mode.json > cluster.json
aws eks create-cluster --cli-input-json file://cluster.json --query 'cluster.status'
aws eks wait cluster-active --name adviento
aws eks describe-cluster --name adviento \
  --query 'cluster.{version:version,estado:status,autoMode:computeConfig.enabled,nodePools:computeConfig.nodePools,endpoint:endpoint}'
```

- `sed` completa la plantilla con tu cuenta y tus dos subnets, y guarda el resultado en `cluster.json`.
- `create-cluster` crea el cluster, y la salida es `CREATING`.
- `aws eks wait cluster-active` espera hasta que el cluster quede activo. En AWS real tarda unos 15 minutos, y en el emulador, menos de un segundo.
- `describe-cluster` muestra un resumen: la versión `1.37`, el estado `ACTIVE`, Auto Mode en `true` y los dos NodePools, `general-purpose` y `system`.

Prueba qué pasa si pides Auto Mode a medias: crea `adviento-roto` con `computeConfig.enabled` en `true`, pero con `storageConfig.blockStorage.enabled` en `false`. Lee el error: Auto Mode es todo o nada.

> [!NOTE]
> El emulador también levanta una API de Kubernetes de prueba para cada cluster, pero todavía cubre poco. Para practicar `kubectl` tienes `kind`.

#### AWS real

**Camino B: la demo en AWS real (para leer)**

**Cuánto cuesta (`us-east-2`):**

| Qué | Precio por hora |
|---|---|
| Control plane de EKS, soporte estándar | USD 0,10 (USD 0,60 en soporte extendido) |
| NAT Gateway que crea `eksctl`, más su IP | USD 0,045 + 0,005 |
| Un nodo `c6a.large` (ejemplo) | USD 0,0765 |
| Recargo de Auto Mode para ese nodo | USD 0,0092 |
| **Total de la demo (una hora con la creación y el borrado)** | **menos de USD 0,30** |

EKS no tiene capa gratuita. El riesgo real es olvidarse del cluster: el control plane y el NAT solos son unos **USD 110 al mes**, más que tus créditos.

Desde CloudShell en `us-east-2`, instala `eksctl` y crea el cluster (tarda unos 15 minutos):

```bash
curl -sLO https://github.com/eksctl-io/eksctl/releases/download/v0.232.0/eksctl_Linux_amd64.tar.gz
curl -sL https://github.com/eksctl-io/eksctl/releases/download/v0.232.0/eksctl_checksums.txt | grep Linux_amd64.tar.gz | sha256sum -c
mkdir -p ~/bin && tar -xzf eksctl_Linux_amd64.tar.gz -C ~/bin && export PATH=~/bin:$PATH

eksctl create cluster --name adviento --region us-east-2 --version 1.37 --enable-auto-mode
```

- Las dos primeras líneas bajan `eksctl` y comprueban con `sha256sum` que el archivo es el original.
- La tercera lo deja en `~/bin` y lo agrega a tu `PATH`.
- `eksctl create cluster` crea el cluster con Auto Mode, junto con su VPC, sus roles y todo lo demás.

Mira lo que no hay:

```bash
kubectl get nodes        # No resources found: todavía no hay nodos
kubectl get nodepools    # general-purpose y system, los de Auto Mode
```

Crea un Deployment y mira cómo aparece un nodo (alrededor de un minuto):

```bash
kubectl create deployment web --image=TU_USUARIO/adviento-app:v1 --replicas=2 --port=8080
kubectl get pods -w      # Pending... y después Running. Ctrl+C para salir
kubectl get nodes -L eks.amazonaws.com/compute-type,node.kubernetes.io/instance-type,karpenter.sh/capacity-type
kubectl port-forward deploy/web 8080:8080 &
curl localhost:8080
```

- Los Pods parten en `Pending`, porque no hay nodos, y pasan a `Running` cuando Auto Mode crea uno.
- `-L` agrega columnas con esos labels del nodo: quién lo administra, qué tipo de instancia es y si es spot u on-demand.
- `port-forward` te deja llamar a la app desde CloudShell, en `localhost:8080`.

Nadie eligió ese tipo de instancia: Auto Mode miró las requests de tus Pods y eligió uno. Borra el Deployment y en unos minutos el nodo también desaparece.
<!-- /tabs -->

**Verifica** (camino A o B, en la misma terminal):

```bash
codeanding verify 22
```

## Reto extra: acceso de solo lectura para tu CI

Tu pipeline de CI necesita **ver** lo que hay en el namespace `adviento` del cluster, y nada más. Crea un rol de IAM `adviento-ci` y dale ese acceso **sin tocar el ConfigMap `aws-auth`**, que ya no se usa en clusters nuevos.

Pistas:
- El cluster tiene `authenticationMode: API`. Busca cómo se llama en EKS lo que une un rol de IAM con el cluster.
- Mira qué políticas de acceso administradas trae AWS. Un alcance de namespace es distinto de uno de cluster.
- Es el RBAC del día 18, pero desde el lado de AWS.

```bash
codeanding verify 22 --extra
```

## Borra todo

<!-- tabs -->
#### Emulador (gratis)

Camino A: `aws eks delete-cluster --name adviento` y después `pkill aws-emulator`.

#### AWS real

Camino B, el mismo día:

```bash
kubectl delete deployment web
eksctl delete cluster --name adviento --region us-east-2 --wait
```

Tarda unos 10 minutos. Después revisa que no quedó nada que cobre:

```bash
aws eks list-clusters --region us-east-2
aws ec2 describe-nat-gateways --region us-east-2 --filter Name=state,Values=available --query 'NatGateways[].NatGatewayId'
aws ec2 describe-addresses --region us-east-2 --query 'Addresses[].PublicIp'
aws ec2 describe-volumes --region us-east-2 --filters Name=status,Values=available --query 'Volumes[].VolumeId'
aws elbv2 describe-load-balancers --region us-east-2 --query 'LoadBalancers[].LoadBalancerName'
aws cloudformation list-stacks --region us-east-2 --stack-status-filter DELETE_FAILED --query 'StackSummaries[].StackName'
```

Todo tiene que salir vacío: no tiene que quedar ningún cluster, NAT Gateway, IP elástica, disco suelto, balanceador ni stack que no se pudo borrar. Si hay un stack en `DELETE_FAILED`, bórralo desde la consola de CloudFormation. Mañana revisa Billing.
<!-- /tabs -->

## Para seguir aprendiendo

- [EKS Auto Mode](https://docs.aws.amazon.com/eks/latest/userguide/automode.html)
- [Access entries de EKS](https://docs.aws.amazon.com/eks/latest/userguide/access-entries.html)
