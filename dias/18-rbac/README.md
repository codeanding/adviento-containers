# Día 18: RBAC y ServiceAccounts

**Hoy:** creas una identidad para una app, le das solo los permisos que necesita y lo compruebas sin adivinar.

## El concepto

- Las personas se autentican con certificados o con OIDC. Las apps y los pipelines usan una **ServiceAccount**.
- **RBAC** son cuatro objetos:
  - **Role**: qué se puede hacer (verbos sobre recursos) **en un namespace**.
  - **ClusterRole**: lo mismo, en todo el cluster.
  - **RoleBinding** y **ClusterRoleBinding**: a quién se le da ese Role.
- Todo está prohibido por defecto. Los permisos solo suman: no existe un "deny".
- `kubectl auth can-i` te dice si una acción está permitida, también para otra identidad con `--as`.
- Los tokens de ServiceAccount ahora **vencen** y están ligados a un Pod o a una duración. Ya no se crea un Secret con un token eterno al crear la ServiceAccount (eso terminó en la 1.24). Para pedir uno a mano: `kubectl create token`.

## Manos a la obra

```bash
k create ns dia18
k config set-context --current --namespace=dia18
```

**1. Una identidad y un permiso**

```bash
k create sa lector
k create role lee-pods --verb=get,list,watch --resource=pods
k create rolebinding lector-lee-pods --role=lee-pods --serviceaccount=dia18:lector
k get role lee-pods -o yaml
```

**2. Pregúntale al API server**

```bash
k auth can-i list pods --as=system:serviceaccount:dia18:lector              # yes
k auth can-i delete pods --as=system:serviceaccount:dia18:lector            # no
k auth can-i list pods -n default --as=system:serviceaccount:dia18:lector   # no: el Role vive en dia18
k auth can-i --list --as=system:serviceaccount:dia18:lector
```

**3. Úsala de verdad, con un token**

```bash
TOKEN=$(k create token lector --duration=10m)
echo $TOKEN | cut -d. -f2 | base64 -d 2>/dev/null; echo
```

Es un JWT. Mira `sub` (quién es) y `exp` (cuándo vence). Ahora arma un contexto de kubectl que use ese token:

```bash
k config set-credentials lector --token=$TOKEN
k config set-context lector --cluster=kind-adviento --user=lector --namespace=dia18
k --context=lector auth whoami
k --context=lector get pods          # funciona
k --context=lector get secrets       # Forbidden
k --context=lector delete pod nada   # Forbidden, aunque el Pod no exista
```

> [!NOTE]
> Con `--token` directo no basta: tu kubeconfig ya trae un certificado de admin, y el API server te autentica con ese. Por eso se arma un contexto aparte.

En 10 minutos el token vence y `k --context=lector get pods` responde `Unauthorized`.

**4. Limpia tu kubeconfig**

```bash
k config delete-context lector
k config delete-user lector
```

**Verifica:**

```bash
codeanding verify 18
```

## Reto extra: un Role mínimo para tu pipeline de CI

Tu pipeline despliega en `dia18` la app de siempre:

```bash
k create deploy web --image=TU_USUARIO/adviento-app:v1 --replicas=2
```

Crea una ServiceAccount `ci` y un Role `ci-deploy` con **lo justo** para que, con un token de `ci`, funcionen estos comandos:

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
- Los logs y el exec son **subrecursos** de `pods`. Para probarlos con `can-i`: `k auth can-i get pods --subresource=log --as=...`.
- Nada de `*` en verbos ni en recursos.

```bash
codeanding verify 18 --extra
```

> [!TIP]
> Al terminar, borra el contexto `ci` de tu kubeconfig y vuelve al namespace `default`: `k config set-context --current --namespace=default`.

## Para seguir aprendiendo

- [Using RBAC Authorization](https://kubernetes.io/docs/reference/access-authn-authz/rbac/)
- [Service Accounts](https://kubernetes.io/docs/concepts/security/service-accounts/)
