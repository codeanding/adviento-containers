# Día 21: ECS y Fargate

Hoy vas a correr tu imagen en AWS sin administrar servidores. Primero lo vamos a armar a mano, con una task definition y un servicio, y después con ECS Express Mode, que lo arma todo con un solo comando.

> [!NOTE]
> La semana 4 es **opcional**, y cada día tiene dos caminos:
> - **A. Gratis y sin cuenta**, con [AWS Emulator](https://docs.aws.amazon.com/emulator/latest/userguide/what-is-service.html), el emulador oficial de AWS. Corre en tu Codespace y responde con la misma API que AWS.
> - **B. En AWS real**, con tu cuenta. Te digo cuánto cuesta y cómo borrar todo al final.
>
> Los comandos son **los mismos** en los dos caminos. Lo único que cambia es a dónde apunta tu terminal.

## El concepto

Si vienes de Kubernetes, ECS te va a sonar conocido:

| ECS | Lo más parecido en Kubernetes |
|---|---|
| **Task definition**: imagen, CPU, memoria, puertos, logs | El `spec` de un Pod |
| **Task**: una task definition corriendo | Un Pod |
| **Service**: mantiene N tasks vivas y las reemplaza si mueren | Un Deployment |
| **Cluster**: agrupa servicios y tasks | Un namespace (más o menos) |

**Fargate** es donde corren las tasks. AWS pone la máquina y tú nunca la ves, así que no hay nodos que parchar. Pagas por la CPU y la memoria que pide cada task, por segundo.

Con `networkMode: awsvpc`, cada task recibe su propia interfaz de red dentro de tu VPC (tu red privada en AWS), con su propia IP, igual que un Pod.

**ECS Express Mode** salió en noviembre de 2025. Le das una imagen y dos roles, y crea por ti el servicio en Fargate, un balanceador (ALB) con HTTPS, el autoescalado y una URL. Es lo que AWS recomienda hoy en vez de App Runner, que ya no acepta clientes nuevos.

## Antes de empezar: elige tu camino

<!-- tabs -->
#### Emulador (gratis)

**Camino A (emulador).** En tu Codespace:

```bash
source dias/21-ecs-fargate/emulador.sh
```

Tiene que ser con `source` y no con `bash`, porque el script deja configuradas variables en tu terminal para que el AWS CLI le hable al emulador. La primera vez instala el AWS CLI y el emulador, así que tarda alrededor de un minuto.

Al final tiene que decir que la terminal habla con AWS Emulator y mostrar la cuenta `000000000000`. Ojo con lo que el emulador **no** hace: no corre tu imagen ni evalúa los permisos de IAM. Responde como respondería la API de AWS, así que vas a ver los mismos estados y errores, pero tu app no va a recibir tráfico.

#### AWS real

**Camino B (AWS real).** Abre [CloudShell](https://console.aws.amazon.com/cloudshell/) en `us-east-2` (Ohio). Ya trae el AWS CLI con tus credenciales y es gratis. Las cuentas nuevas de Latinoamérica quedan en `us-east-2`. Si usas otra región, cámbiala en `task-definition.json`.

Antes de crear nada, ponle una alarma a tu gasto (cambia el correo por el tuyo):

```bash
CUENTA=$(aws sts get-caller-identity --query Account --output text)
aws budgets create-budget --account-id $CUENTA \
  --budget '{"BudgetName":"adviento","BudgetLimit":{"Amount":"1","Unit":"USD"},"TimeUnit":"MONTHLY","BudgetType":"COST"}' \
  --notifications-with-subscribers '[{"Notification":{"NotificationType":"ACTUAL","ComparisonOperator":"GREATER_THAN","Threshold":50,"ThresholdType":"PERCENTAGE"},"Subscribers":[{"SubscriptionType":"EMAIL","Address":"tu@correo.com"}]}]'
```

- La primera línea guarda en `CUENTA` el número de tu cuenta de AWS.
- `aws budgets create-budget` crea un presupuesto de USD 1 al mes, y te manda un correo cuando el gasto real pase el 50 %, es decir, USD 0,50.

**Cuánto cuesta (camino B, `us-east-2`):**

| Qué | Precio | Una hora de hoy |
|---|---|---|
| Task Fargate de 0,25 vCPU y 0,5 GB | USD 0,04048 por vCPU-hora y 0,004445 por GB-hora | ~USD 0,012 |
| IPv4 pública (una por task y una por cada zona del ALB) | USD 0,005 por hora cada una | ~USD 0,02 |
| ALB de Express Mode | USD 0,0225 por hora, más LCU (USD 0,008) | ~USD 0,03 |
| **Total si borras todo al terminar** | | **menos de USD 0,10** |

Fargate no tiene capa gratuita propia. En una cuenta nueva lo pagan los créditos (USD 100 al registrarte). Si te olvidas todo prendido un mes, son unos USD 60. Por eso existe la sección **Borra todo**.
<!-- /tabs -->

## Manos a la obra

Corre todo desde la raíz del repo. En CloudShell, sube `task-definition.json` con *Actions → Upload file*.

**1. El rol que usa ECS para bajar tu imagen y escribir logs**

```bash
CUENTA=$(aws sts get-caller-identity --query Account --output text)
aws iam create-role --role-name ecsTaskExecutionRole \
  --assume-role-policy-document '{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":{"Service":"ecs-tasks.amazonaws.com"},"Action":"sts:AssumeRole"}]}'
aws iam attach-role-policy --role-name ecsTaskExecutionRole \
  --policy-arn arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy
```

- Un **rol de IAM** es una identidad con permisos que un servicio de AWS puede asumir. Es parecido a una ServiceAccount del día 18.
- `--assume-role-policy-document` dice quién puede usar el rol, en este caso el servicio `ecs-tasks.amazonaws.com`, o sea, las tasks de ECS.
- `attach-role-policy` le da al rol una política administrada por AWS con los permisos justos para bajar imágenes y escribir logs.

Si la salida dice `EntityAlreadyExists`, ya tenías el rol. Sigue.

**2. Cluster, logs y task definition**

Abre `dias/21-ecs-fargate/task-definition.json` y cambia `TU_USUARIO` por tu usuario de Docker Hub. Si no tienes tu imagen, cambia `docker.io/TU_USUARIO` por `ghcr.io/codeanding` para usar la imagen de respaldo. Compáralo con un Pod: tiene la imagen, el puerto, la CPU (`256`, un cuarto de vCPU), la memoria (`512` MB) y a dónde van los logs.

```bash
aws ecs create-cluster --cluster-name adviento
aws logs create-log-group --log-group-name /ecs/adviento-app
sed "s/CUENTA/$CUENTA/" dias/21-ecs-fargate/task-definition.json > td.json
aws ecs register-task-definition --cli-input-json file://td.json --query 'taskDefinition.[family,revision]'
```

- `create-cluster` crea el cluster `adviento`. En ECS un cluster vacío no cuesta nada.
- `create-log-group` crea en CloudWatch Logs el grupo donde van a quedar los logs de la app.
- `sed` reemplaza `CUENTA` por el número de tu cuenta y guarda el resultado en `td.json`.
- `register-task-definition` registra la task definition. `--query` filtra la respuesta, y la salida muestra el nombre (`adviento-app`) y la revisión (`1`). Cada vez que la registras de nuevo, la revisión sube.

**3. La red: la VPC por defecto y un security group**

```bash
VPC=$(aws ec2 describe-vpcs --filters Name=is-default,Values=true --query 'Vpcs[0].VpcId' --output text)
echo $VPC   # si dice None: aws ec2 create-default-vpc, y vuelve a correr la línea de arriba
SUBNET=$(aws ec2 describe-subnets --filters Name=vpc-id,Values=$VPC Name=default-for-az,Values=true --query 'Subnets[0].SubnetId' --output text)
SG=$(aws ec2 create-security-group --group-name adviento-web --description "Adviento dia 21" --vpc-id $VPC --query GroupId --output text)
aws ec2 authorize-security-group-ingress --group-id $SG --protocol tcp --port 8080 --cidr 0.0.0.0/0
```

- Cada cuenta trae una **VPC por defecto**. La primera línea guarda su ID en `VPC`.
- Una **subnet** es un tramo de la VPC dentro de una zona. Guardamos la primera de las subnets por defecto en `SUBNET`.
- Un **security group** es un firewall para las interfaces de red. Creamos uno, `adviento-web`, y guardamos su ID en `SG`.
- `authorize-security-group-ingress` abre el puerto 8080 a cualquier IP (`0.0.0.0/0`). Es lo mismo que hacía una NetworkPolicy, pero al revés: aquí todo está cerrado hasta que lo abres.

**4. El servicio**

```bash
aws ecs create-service --cluster adviento --service-name web \
  --task-definition adviento-app --desired-count 1 --launch-type FARGATE \
  --network-configuration "awsvpcConfiguration={subnets=[$SUBNET],securityGroups=[$SG],assignPublicIp=ENABLED}"
aws ecs wait services-stable --cluster adviento --services web
aws ecs describe-services --cluster adviento --services web \
  --query 'services[0].[status,desiredCount,runningCount]'
```

- `create-service` crea el servicio `web`, que mantiene 1 task (`--desired-count 1`) de `adviento-app` corriendo en Fargate.
- `--network-configuration` dice en qué subnet y con qué security group corre la task. `assignPublicIp=ENABLED` le da una IP pública para poder llamarla desde afuera.
- `aws ecs wait services-stable` espera hasta que el servicio tenga corriendo las tasks que pidió.
- La salida del último comando es `ACTIVE`, `1` y `1`: el servicio está activo, pidió 1 task y tiene 1 corriendo.

Camino B: busca la IP pública de la task y llámala.

```bash
TAREA=$(aws ecs list-tasks --cluster adviento --service-name web --query 'taskArns[0]' --output text)
ENI=$(aws ecs describe-tasks --cluster adviento --tasks $TAREA \
  --query "tasks[0].attachments[0].details[?name=='networkInterfaceId'].value" --output text)
IP=$(aws ec2 describe-network-interfaces --network-interface-ids $ENI \
  --query 'NetworkInterfaces[0].Association.PublicIp' --output text)
curl http://$IP:8080
aws logs tail /ecs/adviento-app --since 10m
```

- Las tres primeras líneas van de la task a su interfaz de red (ENI) y de ahí a su IP pública.
- `curl` te responde tu app.
- `aws logs tail` muestra los logs de los últimos 10 minutos, igual que `k logs`.

Ahora detén la task a mano con `aws ecs stop-task --cluster adviento --task $TAREA` y espera un minuto. El servicio levanta otra, igual que un Deployment.

**5. Lo mismo, con ECS Express Mode**

Express Mode necesita un segundo rol, para crear el ALB y el resto de la infraestructura por ti:

```bash
aws iam create-role --role-name ecsInfrastructureRoleForExpressServices \
  --assume-role-policy-document '{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":{"Service":"ecs.amazonaws.com"},"Action":"sts:AssumeRole"}]}'
aws iam attach-role-policy --role-name ecsInfrastructureRoleForExpressServices \
  --policy-arn arn:aws:iam::aws:policy/service-role/AmazonECSInfrastructureRoleforExpressGatewayServices

EXPRESS=$(aws ecs create-express-gateway-service --cluster adviento --service-name adviento-express \
  --execution-role-arn arn:aws:iam::$CUENTA:role/ecsTaskExecutionRole \
  --infrastructure-role-arn arn:aws:iam::$CUENTA:role/ecsInfrastructureRoleForExpressServices \
  --primary-container "image=docker.io/TU_USUARIO/adviento-app:v1,containerPort=8080" \
  --health-check-path /healthz --cpu 256 --memory 512 \
  --scaling-target minTaskCount=1,maxTaskCount=2 \
  --query 'service.serviceArn' --output text)
```

- Los dos primeros comandos crean el rol de infraestructura, esta vez para el servicio `ecs.amazonaws.com`.
- `create-express-gateway-service` crea el servicio con un solo comando. Le pasas los dos roles, la imagen y su puerto, la ruta para revisar la salud (`/healthz`), la CPU y la memoria, y entre cuántas tasks puede escalar. Cambia `TU_USUARIO` igual que en el paso 2.
- El resultado, el identificador (ARN) del servicio, queda guardado en `EXPRESS`.

Si falla con un error de *assume role*, espera un minuto, porque los roles nuevos tardan en propagarse, y repite. El servicio tarda de 3 a 5 minutos en quedar listo. Mira qué creó:

```bash
aws ecs describe-express-gateway-service --service-arn $EXPRESS \
  --query 'service.[status.statusCode,activeConfigurations[0].ingressPaths[0].endpoint]'
```

La salida muestra el estado del servicio y su URL. En el camino A, la URL sale como `null`, porque el emulador no crea un balanceador de verdad.

Camino B: `curl https://<el-endpoint>/` te responde tu app, con HTTPS y una URL propia. En la consola de EC2 vas a ver el balanceador, los target groups y los security groups que armó Express Mode. Todo eso, salvo el ALB, lo hiciste a mano en los pasos 3 y 4.

**Verifica**, en la misma terminal:

```bash
codeanding verify 21
```

## Reto extra: que se apague de noche

Tu servicio `web` corre las 24 horas, aunque nadie lo use de noche. Haz que:

1. Escale **por CPU** entre 1 y 3 tasks, apuntando a un 50 % de uso.
2. **Baje a 0 tasks a las 22:00** y vuelva a 1 a 3 tasks **a las 8:00**, en tu zona horaria (no en UTC).

Pistas:
- No es una opción de ECS, sino de otro servicio, Application Auto Scaling.
- El "recurso" es `service/<cluster>/<servicio>`, y la dimensión es la cantidad deseada de tasks.
- Busca qué métrica predefinida existe para ECS y qué parámetro acepta una zona horaria.
- Es el HPA del día 23, en versión AWS.

```bash
codeanding verify 21 --extra
```

## Borra todo

<!-- tabs -->
#### Emulador (gratis)

Camino A: cierra la terminal o corre `pkill aws-emulator`. El emulador guarda todo en memoria, así que al apagarse se borra.

#### AWS real

Camino B, en este orden:

```bash
CUENTA=$(aws sts get-caller-identity --query Account --output text)
REGION=us-east-2
# 1. Express Mode: borra el servicio y también su ALB, target groups y security groups
aws ecs delete-express-gateway-service --service-arn arn:aws:ecs:$REGION:$CUENTA:service/adviento/adviento-express
# 2. El servicio web (y el autoescalado del reto extra, si lo hiciste)
aws application-autoscaling deregister-scalable-target --service-namespace ecs \
  --resource-id service/adviento/web --scalable-dimension ecs:service:DesiredCount 2>/dev/null
aws ecs delete-service --cluster adviento --service web --force
aws ecs wait services-inactive --cluster adviento --services web adviento-express
# 3. Cluster y task definitions
aws ecs delete-cluster --cluster adviento
for td in $(aws ecs list-task-definitions --family-prefix adviento-app --query 'taskDefinitionArns[]' --output text); do
  aws ecs deregister-task-definition --task-definition $td >/dev/null
  aws ecs delete-task-definitions --task-definitions $td >/dev/null
done
# 4. Logs y security group
aws logs delete-log-group --log-group-name /ecs/adviento-app
aws logs describe-log-groups --query 'logGroups[?contains(logGroupName, `adviento`)].logGroupName' --output text
aws ec2 delete-security-group --group-id $(aws ec2 describe-security-groups \
  --filters Name=group-name,Values=adviento-web --query 'SecurityGroups[0].GroupId' --output text)
```

Si el último comando dice `DependencyViolation`, la interfaz de red de la task todavía se está borrando. Espera un minuto y repítelo. Si `describe-log-groups` muestra otro grupo con `adviento` (el de Express Mode), bórralo con `aws logs delete-log-group`.

Revisa que no quedó nada que cobre:

```bash
aws ecs list-clusters                                                  # sin adviento
aws elbv2 describe-load-balancers --query 'LoadBalancers[].LoadBalancerName'   # vacío
```

Los roles de IAM no cuestan nada. Si quieres borrarlos, usa `aws iam detach-role-policy` y `aws iam delete-role` para cada uno. Mañana revisa Billing.
<!-- /tabs -->

## Para seguir aprendiendo

- [Amazon ECS Express Mode](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/express-service-overview.html)
- [Task definitions para Fargate](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/fargate-tasks-services.html)
