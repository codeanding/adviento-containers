# Día 17: Gateway API, el reemplazo de Ingress
<!-- entornos: codespaces, local -->

Hoy vas a exponer tu app hacia afuera del cluster con Gateway API, y la vamos a comparar con el Ingress de siempre.

## El concepto

El día 10 vimos que un Service `ClusterIP` solo se puede alcanzar desde dentro del cluster. Para que alguien de afuera llegue a tu app por HTTP, con un nombre como `adviento.local` y con rutas distintas para cada parte de la app, necesitas algo más.

La API clásica para eso es **Ingress**. Ingress sigue existiendo y sigue entrando en la CKA. Lo que se retiró fue **ingress-nginx**, el controlador de Ingress más usado: desde el 24 de marzo de 2026 ya no recibe nuevas versiones ni parches de seguridad. Así que si un tutorial te dice "instala ingress-nginx", es un tutorial antiguo.

El reemplazo es **Gateway API**, que reparte el trabajo en tres objetos, pensados para tres roles distintos:

- La **GatewayClass** dice qué implementación se usa, por ejemplo Envoy Gateway, Istio, Cilium o la de tu proveedor de nube. La define quien administra la infraestructura.
- El **Gateway** es el punto de entrada, con sus puertos y protocolos. Lo maneja el equipo de plataforma.
- La **HTTPRoute** dice cómo llega el tráfico a tu Service. La escribe cada equipo de desarrollo, en su propio namespace.

Con Ingress, cosas como repartir el tráfico por porcentajes o elegir el destino según un header se hacían con anotaciones, y cada controlador tenía las suyas. En Gateway API todo eso es parte del estándar, así que funciona igual con cualquier implementación.

En `kind` vamos a usar **cloud-provider-kind**, que implementa `Gateway`, `HTTPRoute`, `Ingress` y los Services de tipo `LoadBalancer`. No instala nada dentro del cluster, sino que corre al lado, en tu máquina, y por cada Gateway crea un contenedor de Envoy, un proxy que recibe el tráfico y lo reparte.

## Manos a la obra

> [!WARNING]
> Este día necesita `kind`. En Killercoda no hay cloud-provider-kind, así que usa Codespaces o tu computador.

**0. Arranca cloud-provider-kind**

Tiene que quedar corriendo mientras practicas.

<!-- tabs -->
#### Codespaces

Ya viene instalado. Déjalo corriendo en segundo plano:

```bash
nohup cloud-provider-kind > /tmp/cloud-provider-kind.log 2>&1 &
```

- `nohup` evita que el proceso se detenga si se cierra la terminal.
- `> /tmp/cloud-provider-kind.log 2>&1` guarda todo lo que imprime en un archivo de log, para que no llene tu terminal.
- El `&` del final lo deja corriendo en segundo plano, así puedes seguir usando la misma terminal.

#### Tu computador

Instala la v0.12.0 desde sus [releases](https://github.com/kubernetes-sigs/cloud-provider-kind/releases/tag/v0.12.0) o con `brew install cloud-provider-kind`, y córrelo en otra terminal. En macOS y en WSL2 tienes que correrlo con `sudo cloud-provider-kind`, y en Windows, desde una terminal abierta como administrador.
<!-- /tabs -->

Al arrancar, cloud-provider-kind instala en el cluster los CRDs de Gateway API, que son las definiciones de los objetos nuevos (`Gateway`, `HTTPRoute` y los demás), y crea su GatewayClass:

```bash
k get crd | grep gateway.networking.k8s.io
k get gatewayclass        # cloud-provider-kind, ACCEPTED True
```

Si `k get gatewayclass` todavía no muestra nada, espera unos segundos y vuelve a intentarlo.

**1. Despliega la app, como siempre**

Hoy usamos la imagen del día 5. Si no la tienes, usa la imagen de respaldo `ghcr.io/codeanding/adviento-app:v1`.

```bash
k create ns dia17
k config set-context --current --namespace=dia17
k create deploy estable --image=TU_USUARIO/adviento-app:v1 --replicas=2 --port=8080
k expose deploy estable --port=80 --target-port=8080
```

Esto ya lo conoces. Creamos un namespace propio, un Deployment `estable` con 2 réplicas y un Service que recibe en el puerto 80 y envía al 8080 de la app.

**2. Crea un Gateway y una ruta**

```bash
cd dias/17-gateway-api
k explain gateway.spec.listeners
k apply -f gateway.yaml
k wait --for=condition=Programmed gateway/entrada --timeout=120s
k get gateway entrada     # ADDRESS y PROGRAMMED True
```

- Revisa [`gateway.yaml`](gateway.yaml). Crea un Gateway `entrada` que usa la GatewayClass `cloud-provider-kind` y tiene un *listener*, es decir, un puerto donde escucha: HTTP en el 80. Con `allowedRoutes.namespaces.from: Same`, solo acepta rutas de su mismo namespace.
- `k explain gateway.spec.listeners` muestra la documentación de los listeners desde el propio cluster.
- `k wait --for=condition=Programmed` espera hasta que el Gateway esté listo para recibir tráfico, con un máximo de 120 segundos. En ese tiempo, cloud-provider-kind levanta el contenedor de Envoy.
- En la salida de `k get gateway entrada`, la columna `ADDRESS` muestra la IP del Gateway y `PROGRAMMED` dice `True`.

Ahora revisa [`ruta.yaml`](ruta.yaml). Es una HTTPRoute `adviento` que se cuelga del Gateway `entrada` con `parentRefs`, y envía todo lo que llega con el nombre `adviento.local` al Service `estable`.

```bash
k apply -f ruta.yaml
k get httproute adviento -o jsonpath='{range .status.parents[0].conditions[*]}{.type}={.status}{"\n"}{end}'
```

El `jsonpath` recorre las condiciones del estado de la ruta y muestra cada una como `tipo=valor`, una por línea. Tienes que ver `Accepted=True`, que significa que el Gateway aceptó la ruta, y `ResolvedRefs=True`, que significa que encontró el Service. Si `ResolvedRefs` sale `False`, el nombre o el puerto del Service no calzan.

**3. Pruébalo**

```bash
GW=$(k get gateway entrada -o jsonpath='{.status.addresses[0].value}')
curl -H "Host: adviento.local" http://$GW/
curl -s -o /dev/null -w "%{http_code}\n" http://$GW/    # 404: sin el hostname, ninguna ruta calza
```

- La primera línea guarda la IP del Gateway en la variable `GW`.
- `curl -H "Host: adviento.local"` envía la petición a esa IP, pero diciendo que va para `adviento.local`. Así es como el Gateway sabe qué ruta usar, y en la salida vas a ver la respuesta de tu app.
- El segundo `curl` envía la petición sin ese nombre. `-s -o /dev/null` descarta la respuesta y `-w "%{http_code}\n"` muestra solo el código HTTP, que es `404`, porque ninguna ruta acepta una petición sin el nombre `adviento.local`.

> [!NOTE]
> Si el primer `curl` no responde, espera unos segundos y vuelve a intentarlo, porque Envoy tarda un poco en quedar listo.
>
> **macOS o Windows con Docker Desktop:** la IP del Gateway vive dentro de la máquina virtual de Docker y no se puede alcanzar desde tu terminal. Para eso, cloud-provider-kind publica el puerto en tu máquina. Búscalo con `docker ps --filter name=kindccm` (es el que apunta a `80/tcp`) y usa `curl -H "Host: adviento.local" http://127.0.0.1:<puerto>/`. Usa `127.0.0.1` y no `localhost`, porque `localhost` puede ir por IPv6 y ahí la conexión se corta. Con OrbStack, la IP del Gateway funciona directo, igual que en Linux.

**4. Haz lo mismo con Ingress**

Para la CKA tienes que conocer los dos. cloud-provider-kind también trae una IngressClass:

```bash
k get ingressclass
k create ingress viejo --rule="viejo.local/*=estable:80"
k get ingress viejo -w     # espera la ADDRESS. Sal con Ctrl+C
curl -H "Host: viejo.local" http://$(k get ingress viejo -o jsonpath='{.status.loadBalancer.ingress[0].ip}')/
```

- `k get ingressclass` muestra la IngressClass `cloud-provider-kind`, marcada como `(default)`.
- `--rule="viejo.local/*=estable:80"` dice "todo lo que llegue a `viejo.local`, en cualquier ruta, va al puerto 80 del Service `estable`".
- `-w` deja el comando abierto hasta que aparezca la IP en la columna `ADDRESS`.
- En el último `curl`, `$(...)` reemplaza esa parte por la IP del Ingress antes de enviar la petición.

Compara el YAML de los dos con `k get ingress viejo -o yaml` y `k get httproute adviento -o yaml`. En el Ingress, la entrada y las rutas van en el mismo objeto. En Gateway API están separadas, y cada equipo toca solo lo suyo.

**Verifica:**

```bash
codeanding verify 17
```

## Reto extra: canary 90/10

Vas a sacar una versión nueva de tu app sin arriesgar a todo el mundo.

1. Crea un Deployment `canary` (1 réplica, tu misma imagen, con `APP_VERSION=v2`) y su Service `canary` en el puerto 80.
2. Cambia la HTTPRoute `adviento` para que el **90%** de las peticiones a `adviento.local` vaya a `estable` y el **10%** a `canary`.
3. Quien mande el header `x-canary: si` llega **siempre** a `canary`, para que tu equipo pruebe la versión nueva antes que nadie.
4. Comprueba el reparto con 200 peticiones:

```bash
for i in $(seq 1 200); do curl -s -H "Host: adviento.local" http://$GW/; done | grep -o '(v[12])' | sort | uniq -c
```

Este comando hace 200 peticiones, se queda solo con la versión de cada respuesta y cuenta cuántas hubo de cada una.

Pistas:
- `k explain httproute.spec.rules.backendRefs.weight`.
- `k explain httproute.spec.rules.matches.headers`. Una regla puede tener sus propios `matches` y sus propios `backendRefs`.
- No va a dar 180 y 20 exactos, porque el reparto es por probabilidad.

```bash
codeanding verify 17 --extra
```

> [!WARNING]
> Al terminar, vuelve al namespace `default` con `k config set-context --current --namespace=default` y detén cloud-provider-kind con `pkill -f cloud-provider-kind`, o con `Ctrl+C` en su terminal. Al detenerse borra sus contenedores `kindccm-...`. Si lo vuelves a arrancar otro día, tienes que volver a crear los Gateways que sigan en el cluster.

## Para seguir aprendiendo

- [Gateway API](https://gateway-api.sigs.k8s.io/)
- [cloud-provider-kind](https://github.com/kubernetes-sigs/cloud-provider-kind)
