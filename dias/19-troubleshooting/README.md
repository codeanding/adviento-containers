# Día 19: Troubleshooting y probes

**Hoy:** diagnosticas un Pod que se cae, uno que nunca recibe tráfico y entras a un contenedor que no tiene shell. Día liviano.

## El concepto

- El orden que te saca de casi todo: `k get` → `k describe` (mira los **Events** al final) → `k logs`.
- **CrashLoopBackOff:** el contenedor arranca, muere y Kubernetes lo reintenta cada vez más lento. Mientras espera, `k logs` muestra la salida del intento que murió. Si el contenedor ya volvió a arrancar, la del intento anterior está en `k logs --previous`.
- **readinessProbe:** "¿puedo recibir tráfico?". Si falla, el Pod sigue vivo pero sale de los endpoints del Service.
- **livenessProbe:** "¿sigo vivo?". Si falla, el kubelet reinicia el contenedor. Una liveness mal puesta crea un CrashLoop que antes no existía.
- **`kubectl debug`** agrega un **contenedor efímero** al Pod, con las herramientas que tu imagen distroless no trae. Usa `--profile=general`: el perfil por defecto (`legacy`) se va a deprecar.

## Manos a la obra

```bash
k create ns dia19
k config set-context --current --namespace=dia19
cd dias/19-troubleshooting
```

**1. Un Pod que se cae**

```bash
k run choca --image=TU_USUARIO/adviento-app:v1 --env=PORT=ocho-mil
k get pod choca -w        # Error, CrashLoopBackOff. Sal con Ctrl+C
k describe pod choca | grep -A4 "Last State"
k logs choca
k get events --sort-by=.lastTimestamp | tail -5
```

`lookup tcp/ocho-mil: unknown port`. La config estaba mal, no la imagen. Arréglalo:

```bash
k delete pod choca
k run choca --image=TU_USUARIO/adviento-app:v1 --env=PORT=8080
```

**2. Un Pod que nunca recibe tráfico**

Cambia `TU_USUARIO` en [`web.yaml`](web.yaml) y aplícalo:

```bash
k apply -f web.yaml
k get pods -l app=web      # Running, pero 0/1
k describe svc web | grep Endpoints    # vacío
k describe pod -l app=web | grep -i readiness
```

El Pod corre, pero la readiness pregunta en el puerto 3000 y la app escucha en el 8080. Corrígelo en el Deployment:

```bash
k edit deploy web          # readinessProbe.httpGet.port: 8080
k rollout status deploy web
k describe svc web | grep Endpoints    # dos IPs
```

**3. Entra a un contenedor sin shell**

```bash
POD=$(k get pod -l app=web -o jsonpath='{.items[0].metadata.name}')
k exec -it $POD -- sh      # no hay sh: es distroless
k debug -it $POD --image=busybox:1.38 --target=app --profile=general -- sh
```

Dentro del contenedor efímero:

```sh
ps                          # ves el proceso /app de la app (PID 1)
wget -qO- localhost:8080/healthz
ls /proc/1/root/            # el filesystem del contenedor de la app
exit
```

`--target=app` comparte el espacio de procesos con el contenedor `app`. El contenedor efímero queda en el Pod hasta que el Pod muere: `k get pod $POD -o jsonpath='{.spec.ephemeralContainers[*].name}'`.

**Verifica:**

```bash
codeanding verify 19
```

## Reto extra: el Pod terco

[`terco.yaml`](terco.yaml) crea un Pod que **nunca** pasa a Ready. Cambia `TU_USUARIO` y aplícalo:

```bash
k apply -f terco.yaml
```

Haz que `terco` quede Ready (condición `Ready=True`) **sin borrar probes, contenedores ni el ConfigMap**. Hay más de una falla, y una de ellas no se ve en `k get pod`.

Pistas:
- Un Pod que muestra `2/2` en `READY` puede no estar Ready. Mira `k get pod terco -o wide` y las `conditions` del Pod.
- Casi nada del spec de un Pod se puede cambiar en caliente. Corrige el YAML y recrea con `k replace --force -f terco.yaml`.
- `envFrom` carga las variables al arrancar el contenedor. Si cambias el ConfigMap, el Pod viejo no se entera.
- `k explain pod.spec.readinessGates`. Una condición también se puede escribir: `k patch ... --subresource=status`.

```bash
codeanding verify 19 --extra
```

> [!TIP]
> Al terminar, vuelve al namespace `default`: `k config set-context --current --namespace=default`.

## Para seguir aprendiendo

- [Debug Running Pods](https://kubernetes.io/docs/tasks/debug/debug-application/debug-running-pod/)
- [Liveness, Readiness y Startup Probes](https://kubernetes.io/docs/concepts/configuration/liveness-readiness-startup-probes/)
