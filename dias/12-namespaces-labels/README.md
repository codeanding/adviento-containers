# Día 12: Namespaces, labels, ResourceQuota y LimitRange

Hoy vamos a ponerle límites a un namespace y vas a ver cómo Kubernetes rechaza lo que no cabe. Es sábado, así que es un día liviano.

## El concepto

Cuando varios equipos comparten un cluster, cada uno necesita su espacio y nadie debería poder usar todos los recursos. Para eso hay cuatro piezas que trabajan juntas.

Un **namespace** separa recursos, por ejemplo por equipo o por ambiente. Los nombres solo tienen que ser únicos dentro de cada namespace, así que puedes tener un Pod `web` en `equipo-a` y otro `web` en `equipo-b` sin problema. Algunos objetos, como los nodos y los PersistentVolumes, no pertenecen a ningún namespace porque son de todo el cluster.

Los **labels** son pares `clave=valor` que le pones a cualquier objeto. Por sí solos no hacen nada, pero los **selectors** los usan para elegir objetos. Así es como un Service encuentra sus Pods y un Deployment encuentra sus ReplicaSets, como vimos en los días 9 y 10. Kubernetes recomienda algunos labels que empiezan con `app.kubernetes.io/`, como `app.kubernetes.io/name`, para que distintas herramientas entiendan qué es cada cosa.

Una **ResourceQuota** pone un tope al namespace completo, por ejemplo cuántos Pods puede haber en total o cuánta CPU y memoria pueden pedir entre todos. Cuando algo nuevo no cabe, el API server lo rechaza en el momento de crearlo.

Un **LimitRange** pone reglas para cada contenedor del namespace, como valores por defecto y máximos. Esto es importante porque, si la quota limita CPU o memoria, todo Pod tiene que declarar sus `requests`, y el que no los declara se rechaza. El LimitRange evita eso completando los valores que falten.

## Manos a la obra

Hoy todos los comandos usan `-n equipo-a`, que le indica a `kubectl` en qué namespace trabajar sin cambiar el que tienes por defecto.

**1. Crea un namespace con quota**

```bash
k create ns equipo-a
k get ns equipo-a --show-labels
k create quota cuota -n equipo-a --hard=pods=3,requests.cpu=1,requests.memory=512Mi,limits.memory=1Gi
k describe quota cuota -n equipo-a
```

- `k create ns equipo-a` crea el namespace. `--show-labels` muestra sus labels, y vas a ver que Kubernetes le puso uno solo: `kubernetes.io/metadata.name=equipo-a`. Ese label sirve, por ejemplo, para elegir namespaces en una NetworkPolicy.
- `k create quota cuota` crea una ResourceQuota llamada `cuota`. Cada valor de `--hard` es un tope para todo el namespace: 3 Pods, 1 CPU de requests, 512Mi de requests de memoria y 1Gi de límites de memoria.
- `k describe quota` muestra dos columnas: `Used`, lo que ya se está usando, y `Hard`, el tope. Por ahora todo está en 0.

Ahora intenta crear un Pod:

```bash
k run p1 -n equipo-a --image=nginx:1.30-alpine
```

La salida es `must specify limits.memory for: p1; requests.cpu for: p1; requests.memory for: p1`. Como la quota limita CPU y memoria, Kubernetes necesita saber cuánto va a pedir el Pod para poder sumarlo, y este Pod no lo dice. Por eso lo rechaza antes de crearlo.

**2. Agrega valores por defecto con un LimitRange**

El LimitRange no tiene comando imperativo, así que vamos a usar el archivo [`limites.yaml`](limites.yaml) de esta carpeta. Le da a cada contenedor un request por defecto de `100m` de CPU (una décima de CPU) y `64Mi` de memoria, un límite por defecto de `200m` y `128Mi`, y un máximo de `256Mi` de memoria.

```bash
k apply -f dias/12-namespaces-labels/limites.yaml
k describe limitrange limites -n equipo-a
```

En la salida de `describe` vas a ver esos valores en las columnas `Default Request`, `Default Limit` y `Max`.

Ahora crea los Pods, esta vez con labels:

```bash
k run p1 -n equipo-a --image=nginx:1.30-alpine -l app.kubernetes.io/name=web,tier=front
k run p2 -n equipo-a --image=nginx:1.30-alpine -l app.kubernetes.io/name=web,tier=front
k run p3 -n equipo-a --image=nginx:1.30-alpine -l app.kubernetes.io/name=web,tier=back
k get pod p1 -n equipo-a -o jsonpath='{.spec.containers[0].resources}'
k describe quota cuota -n equipo-a
```

- `-l` le pone labels al Pod, separados por comas. Los tres son `app.kubernetes.io/name=web`, pero `p3` es `tier=back` y los otros dos `tier=front`.
- El `jsonpath` muestra solo los recursos del primer contenedor de `p1`. Vas a ver `requests` y `limits` aunque no escribiste ninguno, porque el LimitRange los completó al momento de crear el Pod.
- En `describe quota` ahora la columna `Used` dice `pods 3`, `requests.cpu 300m` y `limits.memory 384Mi`, que son los valores por defecto multiplicados por tres.

Ya no queda espacio para más Pods. Prueba con un cuarto:

```bash
k run p4 -n equipo-a --image=nginx:1.30-alpine
```

La salida es `exceeded quota: cuota, requested: pods=1, used: pods=3, limited: pods=3`. Esta vez el Pod sí tenía recursos, pero ya se ocupó el máximo de 3 Pods.

**3. Elige Pods con selectors**

```bash
k get pods -n equipo-a -L tier
k get pods -n equipo-a -l tier=front
k get pods -n equipo-a -l 'tier in (front,back)'
k get pods -n equipo-a -l '!tier'
k label pod p3 -n equipo-a tier=front --overwrite
k get pods -A -l app.kubernetes.io/name=web
```

- `-L tier` (con mayúscula) no filtra nada, solo agrega una columna `TIER` con el valor de ese label en cada Pod.
- `-l tier=front` (con minúscula) filtra y muestra solo los Pods con ese label, o sea `p1` y `p2`.
- `'tier in (front,back)'` elige los Pods cuyo `tier` sea cualquiera de esos valores. Las comillas simples son necesarias para que la terminal no interprete los paréntesis.
- `'!tier'` elige los Pods que no tienen el label `tier`. Como los tres lo tienen, la salida es `No resources found`. Aquí las comillas simples evitan que la terminal interprete el `!`.
- `k label ... --overwrite` cambia el valor de un label que ya existe. Sin `--overwrite`, `kubectl` se niega para que no lo cambies por error.
- `-A` busca en todos los namespaces. Este comando es útil para encontrar algo cuando no sabes en qué namespace quedó.

**Verifica:**

```bash
codeanding verify 12
```

## Reto extra: la quota que bloquea un Deployment

Aplica [`reto-tienda.yaml`](reto-tienda.yaml). Crea un namespace `equipo-b` con su propia quota y un Deployment `tienda` de 4 réplicas.

```bash
k apply -f dias/12-namespaces-labels/reto-tienda.yaml
k get deploy -n equipo-b
```

`k apply` dice `created` y no muestra ningún error. Sin embargo, el Deployment se queda en `3/4`.

1. Encuentra el mensaje exacto que explica por qué falta un Pod. No lo vas a encontrar en `k describe deploy`.
2. Arréglalo para que quede en `4/4` **sin cambiar la ResourceQuota ni las 4 réplicas**, y sin quitar los `requests`.
3. Ojo, que la solución más obvia se traba a la mitad. Entiende por qué antes de destrabarla.

Pistas:
- ¿Quién crea los Pods de un Deployment? Busca los eventos de ese objeto, o usa `k get events -n equipo-b --field-selector reason=FailedCreate`.
- Haz la cuenta: 4 réplicas por cuánta CPU cada una, contra cuánta CPU permite la quota.
- Durante un rolling update conviven Pods viejos y nuevos. ¿Cuánta quota ocupan juntos?
- `k explain deploy.spec.strategy.type`.

```bash
codeanding verify 12 --extra
```

## Para seguir aprendiendo

- [Resource Quotas](https://kubernetes.io/docs/concepts/policy/resource-quotas/)
- [Limit Ranges](https://kubernetes.io/docs/concepts/policy/limit-range/)
