# Día 15: Requests, limits y dónde cae tu Pod

**Hoy:** le dices a Kubernetes cuánto necesita tu app, cambias la CPU sin reiniciar y decides en qué nodo cae cada Pod.

## El concepto

- **requests** es lo que el scheduler reserva para tu Pod. Si ningún nodo tiene ese espacio libre, el Pod queda en `Pending`.
- **limits** es el techo. Si pasas el límite de CPU, te frenan (throttling). Si pasas el de memoria, te matan (`OOMKilled`).
- Según cómo los pongas, el Pod tiene una **clase QoS**. Cuando un nodo se queda sin memoria, se desaloja primero a los `BestEffort`:
  - **BestEffort**: sin requests ni limits.
  - **Burstable**: con requests, pero menores que los limits o sin limits.
  - **Guaranteed**: requests = limits, en CPU y memoria, en todos los contenedores.
- **Cambio en caliente (in-place resize):** desde la 1.35 cambias CPU y memoria de un Pod vivo sin recrearlo, con el subrecurso `resize`. Ya no hay que borrar el Pod.
- **Taint** (en el nodo): "aquí no entra nadie". **Toleration** (en el Pod): "a mí ese taint no me molesta". Una toleration **permite** entrar, pero no **obliga**.
- **Node affinity** (en el Pod): "quiero caer en un nodo con esta label". Para dedicar un nodo se usan los dos juntos.

## Manos a la obra

```bash
k create ns dia15
k config set-context --current --namespace=dia15
```

**1. Las tres clases de QoS**

```bash
k create deploy web --image=TU_USUARIO/adviento-app:v1 --replicas=2
k get pods -o custom-columns=NAME:.metadata.name,QOS:.status.qosClass     # BestEffort

k set resources deploy web --requests=cpu=100m,memory=32Mi
k rollout status deploy web
k get pods -o custom-columns=NAME:.metadata.name,QOS:.status.qosClass     # Burstable

k set resources deploy web --limits=cpu=100m,memory=32Mi
k rollout status deploy web
k get pods -o custom-columns=NAME:.metadata.name,QOS:.status.qosClass     # Guaranteed
```

Cada `set resources` recrea los Pods. Los viejos quedan unos segundos en `Terminating`.

**2. Un Pod que no cabe**

```bash
k run glotona --image=TU_USUARIO/adviento-app:v1 \
  --overrides='{"spec":{"containers":[{"name":"glotona","image":"TU_USUARIO/adviento-app:v1","resources":{"requests":{"cpu":"64"}}}]}}'
k get pod glotona
k describe pod glotona | tail -3
```

`Insufficient cpu`: nadie tiene 64 CPUs libres. El Pod no falla, espera para siempre. Bórralo: `k delete pod glotona`.

**3. Más CPU sin reiniciar**

```bash
k run elastica --image=TU_USUARIO/adviento-app:v1 --dry-run=client -o yaml \
  | k set resources --local -f - --requests=cpu=100m,memory=32Mi --limits=cpu=100m,memory=32Mi -o yaml \
  | k apply -f -
k get pod elastica -o jsonpath='{.status.qosClass}{"\n"}'
```

Intenta cambiar la CPU como siempre:

```bash
k patch pod elastica -p '{"spec":{"containers":[{"name":"elastica","resources":{"requests":{"cpu":"300m"},"limits":{"cpu":"300m"}}}]}}'
```

`Forbidden`. Ahora con el subrecurso `resize`:

```bash
k patch pod elastica --subresource resize \
  -p '{"spec":{"containers":[{"name":"elastica","resources":{"requests":{"cpu":"300m"},"limits":{"cpu":"300m"}}}]}}'
k get pod elastica -o jsonpath='{.status.containerStatuses[0].resources}{"\n"}'
k get pod elastica    # RESTARTS 0
```

La CPU cambió y el contenedor no se reinició. Lo que no puedes hacer es cambiar la clase QoS: prueba poner un limit distinto del request.

> [!NOTE]
> Si haces resize a un Pod de un Deployment, el cambio dura lo que dure ese Pod. El próximo Pod nace con lo que diga el Deployment.

**4. Un nodo dedicado**

Imagina que `adviento-worker2` tiene una GPU y quieres que solo entren las cargas que la usan:

```bash
k taint node adviento-worker2 dedicado=gpu:NoSchedule
k label node adviento-worker2 gpu=true
k scale deploy web --replicas=4
k get pods -o wide    # los Pods nuevos caen en adviento-worker
```

Los Pods que ya estaban en `adviento-worker2` siguen ahí: `NoSchedule` no desaloja (eso lo hace `NoExecute`).

Ahora un Pod `gpu` que **tolere** el taint y **pida** el nodo con la label. Genera el YAML:

```bash
k run gpu --image=TU_USUARIO/adviento-app:v1 --dry-run=client -o yaml > gpu.yaml
k explain pod.spec.affinity.nodeAffinity.requiredDuringSchedulingIgnoredDuringExecution
```

Y agrega en `spec`:

```yaml
  tolerations:
  - key: dedicado
    operator: Equal
    value: gpu
    effect: NoSchedule
  affinity:
    nodeAffinity:
      requiredDuringSchedulingIgnoredDuringExecution:
        nodeSelectorTerms:
        - matchExpressions:
          - key: gpu
            operator: In
            values: ["true"]
```

```bash
k apply -f gpu.yaml
k get pod gpu -o wide    # adviento-worker2
```

Prueba quitar la `affinity` y recrear el Pod varias veces: a veces cae en `adviento-worker`. La toleration sola no basta.

Al final, quita el taint (el reto extra lo necesita): `k taint node adviento-worker2 dedicado-`

**Verifica:**

```bash
codeanding verify 15
```

## Reto extra: reparto parejo entre nodos

Crea un Deployment `repartido` con 4 réplicas de tu imagen que cumpla:

1. Exactamente **2 Pods en `adviento-worker`** y **2 en `adviento-worker2`**.
2. Ninguno en el control plane.
3. Si un nodo ya tiene un Pod más que el otro, el siguiente **no puede** caer ahí: queda en `Pending` antes que desbalancearse.
4. Después de `k rollout restart deploy repartido`, el reparto sigue siendo 2 y 2.

Sin `nodeName`, sin `nodeSelector` y sin affinity. Solo `topologySpreadConstraints`.

Pistas:
- `k explain pod.spec.topologySpreadConstraints`. Mira `maxSkew`, `whenUnsatisfiable` y `topologyKey`.
- Si 2 réplicas quedan en `Pending` y el evento habla de "topology spread constraints", cuenta cuántos nodos ve el scheduler como dominio. ¿El control plane cuenta? Busca `nodeTaintsPolicy`.
- Si tras el restart queda 3 y 1, el scheduler contó también los Pods viejos que estaban terminando. Busca `matchLabelKeys`.

```bash
codeanding verify 15 --extra
```

> [!TIP]
> Al terminar, vuelve al namespace `default`: `k config set-context --current --namespace=default`.

## Para seguir aprendiendo

- [Resize de CPU y memoria en caliente](https://kubernetes.io/docs/tasks/configure-pod-container/resize-container-resources/)
- [Pod Topology Spread Constraints](https://kubernetes.io/docs/concepts/scheduling-eviction/topology-spread-constraints/)
