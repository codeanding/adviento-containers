# Día 18: RBAC y ServiceAccounts

Hoy vas a crear una identidad para una app, le vas a dar solo los permisos que necesita y lo vamos a comprobar sin adivinar.

## El concepto

Cada vez que alguien le habla al API server, Kubernetes se hace dos preguntas. La primera es quién eres, y eso se llama **autenticación**. La segunda es si tienes permiso para lo que pides, y eso se llama **autorización**.

Las personas se autentican con certificados o con un proveedor de identidad (OIDC). Tu kubeconfig de kind, por ejemplo, trae un certificado de administrador. Las apps y los pipelines, en cambio, usan una **ServiceAccount**, una identidad que vive dentro de un namespace. Cada Pod corre con una, y si no le dices cuál, usa la ServiceAccount `default` de su namespace.

La autorización la hace **RBAC** (*Role-Based Access Control*, control de acceso basado en roles), con cuatro objetos:

- Un **Role** dice qué se puede hacer **dentro de un namespace**. Es una lista de reglas, y cada regla junta verbos (`get`, `list`, `create`, `delete` y otros) con recursos (`pods`, `deployments`, `secrets` y otros).
- Un **ClusterRole** es lo mismo, pero vale en todo el cluster.
- Un **RoleBinding** le entrega un Role a alguien, que puede ser una persona, un grupo o una ServiceAccount.
- Un **ClusterRoleBinding** le entrega un ClusterRole a alguien en todo el cluster.

En RBAC todo está prohibido por defecto, y los permisos solo suman: no existe una regla para negar algo. Si una identidad no puede hacer algo, es porque ningún Role se lo dio.

Para saber si una acción está permitida, no hace falta probar a ciegas. `kubectl auth can-i` le pregunta al API server, y con `--as` puedes preguntar en nombre de otra identidad.

Un último cambio importante: los tokens de las ServiceAccounts ahora **vencen**. Hasta Kubernetes 1.24, crear una ServiceAccount creaba también un Secret con un token que no vencía nunca. Hoy los tokens duran un tiempo limitado, o lo que dure el Pod que los usa, y si necesitas uno a mano lo pides con `kubectl create token`.

## Manos a la obra

```bash
k create ns dia18
k config set-context --current --namespace=dia18
```

Igual que los días anteriores, creamos un namespace propio y lo dejamos como namespace por defecto.

**1. Una identidad y un permiso**

```bash
k create sa lector
k create role lee-pods --verb=get,list,watch --resource=pods
k create rolebinding lector-lee-pods --role=lee-pods --serviceaccount=dia18:lector
k get role lee-pods -o yaml
```

- `k create sa lector` crea una ServiceAccount llamada `lector`. `sa` es la forma corta de `serviceaccount`.
- `k create role lee-pods` crea un Role que permite los verbos `get` (ver uno), `list` (listarlos) y `watch` (seguir sus cambios) sobre los Pods.
- `k create rolebinding` une el Role `lee-pods` con la ServiceAccount. `--serviceaccount=dia18:lector` va en el formato `namespace:nombre`.
- En la salida del último comando vas a ver la sección `rules`, con `apiGroups: [""]`, `resources: [pods]` y los tres verbos. El grupo vacío `""` es el grupo principal de la API, donde están los Pods, los Services y los Secrets. Los Deployments, en cambio, están en el grupo `apps`.

**2. Pregúntale al API server**

```bash
k auth can-i list pods --as=system:serviceaccount:dia18:lector              # yes
k auth can-i delete pods --as=system:serviceaccount:dia18:lector            # no
k auth can-i list pods -n default --as=system:serviceaccount:dia18:lector   # no: el Role vive en dia18
k auth can-i --list --as=system:serviceaccount:dia18:lector
```

- `--as=system:serviceaccount:dia18:lector` hace la pregunta en nombre de la ServiceAccount. Así se escribe su nombre completo de usuario: `system:serviceaccount:<namespace>:<nombre>`.
- La salida del primero es `yes`, porque el Role permite `list`. La del segundo es `no`, porque el Role no incluye `delete`.
- El tercero también responde `no`, porque un Role solo vale en su namespace, y en `default` la ServiceAccount no tiene nada.
- `--list` muestra todo lo que esa identidad puede hacer. Además de los Pods, vas a ver algunos permisos que Kubernetes le da a cualquier identidad autenticada, como preguntar por sus propios permisos.

**3. Úsala de verdad, con un token**

```bash
TOKEN=$(k create token lector --duration=10m)
echo $TOKEN | cut -d. -f2 | base64 -d 2>/dev/null; echo
```

- `k create token lector --duration=10m` pide un token para `lector` que vence en 10 minutos, y lo guardamos en la variable `TOKEN`.
- El token es un JWT, un texto en tres partes separadas por puntos. `cut -d. -f2` se queda con la segunda parte, que es la que trae los datos, y `base64 -d` la decodifica. El `2>/dev/null` oculta los errores de `base64`, por si algún sistema reclama por el formato.

En la salida, `sub` dice quién es (`system:serviceaccount:dia18:lector`) y `exp` dice cuándo vence, en segundos desde 1970. Ahora vamos a armar un contexto de kubectl que use ese token:

```bash
k config set-credentials lector --token=$TOKEN
k config set-context lector --cluster=kind-adviento --user=lector --namespace=dia18
k --context=lector auth whoami
k --context=lector get pods          # funciona
k --context=lector get secrets       # Forbidden
k --context=lector delete pod nada   # Forbidden, aunque el Pod no exista
```

- `k config set-credentials lector` guarda en tu kubeconfig un usuario `lector` que se autentica con el token.
- `k config set-context lector` crea un contexto que junta el cluster `kind-adviento` con ese usuario y el namespace `dia18`.
- `--context=lector` corre un solo comando con ese contexto, sin cambiar el que usas normalmente.
- `k auth whoami` muestra con qué identidad te reconoce el API server, y en la salida vas a ver `system:serviceaccount:dia18:lector`.
- `get pods` funciona, aunque responde `No resources found` porque no hay Pods en el namespace. `get secrets` responde `Forbidden`, y el mensaje dice exactamente qué verbo y qué recurso faltaron.
- `delete pod nada` también responde `Forbidden`, aunque ese Pod no existe. El API server revisa los permisos antes de buscar el objeto.

> [!NOTE]
> Usar `--token` directo en cada comando no basta, porque tu kubeconfig ya trae un certificado de administrador y el API server te autentica con ese. Por eso armamos un contexto aparte.
>
> Si estás en Killercoda, el cluster no se llama `kind-adviento` sino `kubernetes`, así que usa `--cluster=kubernetes`. Si no sabes cómo se llama el tuyo, búscalo con `k config get-clusters`.

Cuando pasen unos 10 minutos, el token vence y `k --context=lector get pods` responde `You must be logged in to the server (Unauthorized)`. Ya no es un problema de permisos, sino que el API server dejó de reconocer el token.

**4. Limpia tu kubeconfig**

```bash
k config delete-context lector
k config delete-user lector
```

Estos dos comandos borran el contexto y el usuario que agregamos, para que el token no quede guardado en tu kubeconfig.

**Verifica:**

```bash
codeanding verify 18
```

## Reto extra: un Role mínimo para tu pipeline de CI

Tu pipeline despliega en `dia18` la app de siempre:

```bash
k create deploy web --image=TU_USUARIO/adviento-app:v1 --replicas=2
```

Si no tienes tu imagen del día 5, usa la imagen de respaldo `ghcr.io/codeanding/adviento-app:v1`.

Crea una ServiceAccount `ci` y un Role `ci-deploy` con **lo justo** para que, con un token de `ci` y un contexto `ci` armado igual que en el paso 3, funcionen estos comandos:

```bash
k --context=ci set env deploy/web APP_VERSION=v2
k --context=ci rollout status deploy/web
k --context=ci rollout undo deploy/web
k --context=ci logs deploy/web
```

Y que **fallen** estos:

```bash
k --context=ci delete deploy web
k --context=ci create deploy otra --image=busybox:1.38
k --context=ci get secrets
k --context=ci exec deploy/web -- ls
k --context=ci -n default get deploy
```

Pistas:
- Parte con `k create role ... --dry-run=client -o yaml` y ve agregando reglas según lo que falle. El mensaje de `Forbidden` dice exactamente qué verbo y qué recurso faltó.
- `rollout undo` necesita leer algo que no es un Deployment.
- Los logs y el exec son **subrecursos** de `pods`. Para probarlos con `can-i`, usa `k auth can-i get pods --subresource=log --as=...`.
- Nada de `*` en verbos ni en recursos.

```bash
codeanding verify 18 --extra
```

> [!TIP]
> Al terminar, borra el contexto y el usuario `ci` de tu kubeconfig con `k config delete-context ci` y `k config delete-user ci`, y vuelve al namespace `default` con `k config set-context --current --namespace=default`.

## Para seguir aprendiendo

- [Using RBAC Authorization](https://kubernetes.io/docs/reference/access-authn-authz/rbac/)
- [Service Accounts](https://kubernetes.io/docs/concepts/security/service-accounts/)
