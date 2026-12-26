# Día 20: Reto del fin de semana: romper la app y arreglarla

Alguien desplegó la app del adviento con prisa, y quedó con **4 fallas** escondidas. Hoy las vas a encontrar con lo que vimos durante la semana y vas a dejar la app sana.

## El reto

> [!NOTE]
> En Killercoda no tienes el repo, así que primero clónalo con `git clone https://github.com/codeanding/adviento-containers` y entra a la carpeta `adviento-containers`.

Despliega la app rota con tu usuario de Docker Hub:

```bash
cd dias/20-reto-romper
./romper.sh TU_USUARIO
k config set-context --current --namespace=dia20
```

- `./romper.sh TU_USUARIO` corre el script que despliega la app, usando tu imagen. Si no tienes tu imagen del día 5, usa la de respaldo con `./romper.sh ghcr.io/codeanding`.
- El último comando deja `dia20` como namespace por defecto, igual que los días anteriores.

El script crea en el namespace `dia20` un Deployment `adviento` con 3 réplicas, un Service `adviento`, una ResourceQuota, una NetworkPolicy y un Pod `cliente` que le pregunta a la app cada 5 segundos. Para ver lo que recibe:

```bash
k logs cliente -f
```

`-f` (de *follow*) deja los logs abiertos y va mostrando las líneas nuevas. Sal con `Ctrl+C`.

Ahora mismo, `cliente` dice `sin respuesta`. Tu misión es que diga `Hola desde el Adviento de Containers`.

> [!IMPORTANT]
> No leas el script para encontrar las fallas. Los manifiestos van comprimidos a propósito, para que las busques en el cluster, como en un incidente real.

## Las reglas

| | Al final tiene que pasar esto | Lo vimos el |
|---|---|---|
| 1 | El Deployment `adviento` tiene **3 de 3** réplicas Ready, con tu imagen `TU_USUARIO/adviento-app:v1` | días 9 y 19 |
| 2 | El Service `adviento` tiene 3 endpoints | día 10 |
| 3 | `cliente` recibe respuesta por `http://adviento/` | días 10 y 19 |
| 4 | La ResourceQuota `cuota` **sigue existiendo**, limita los Pods y deja espacio para la prueba de la regla 5 | día 12 |
| 5 | La NetworkPolicy `solo-cliente` **sigue existiendo**, y solo `cliente` puede hablarle a la app | día 10 |
| 6 | No vale bajar las réplicas ni borrar la quota o la NetworkPolicy | |

## Pistas, por si te trabas

Úsalas de a una.

1. Empieza por `k get all` y `k get events --sort-by=.lastTimestamp`. Cada falla deja una huella distinta.
2. Si pides 3 réplicas y solo existen 2 Pods, el error no está en un Pod, sino en quien los crea. Prueba con `k describe rs`.
3. Arreglar una falla puede no bastar si otra te bloquea el rollout. El orden importa.
4. Cuando `cliente` pase de `Connection refused` a `download timed out`, avanzaste. El Service ya encuentra Pods, pero algo corta los paquetes en el camino.
5. Una NetworkPolicy habla del puerto del **Pod**, no del Service.

Para comprobar la regla 5, un Pod sin la label de `cliente` **no** debe recibir respuesta:

```bash
k run intruso --image=busybox:1.38 --restart=Never --rm -it -- wget -qO- -T 3 http://adviento/
```

- `k run intruso` crea un Pod temporal con busybox, sin la label `rol=cliente`.
- `--restart=Never` hace que corra una sola vez, y `--rm` lo borra al terminar.
- `wget -qO- -T 3 http://adviento/` le pide la página a la app y se rinde a los 3 segundos.

Si la NetworkPolicy está bien, la salida es `wget: download timed out`. Si en cambio ves la respuesta de la app, la NetworkPolicy está dejando pasar a cualquiera.

## Verifica

```bash
codeanding verify 20
```

La plataforma revisa cada regla y te dice cuál falta.

## Comparte

Cuando pase, cuenta en LinkedIn con `#AdvientoContainers` cuál falla te costó más y qué comando te dio la pista. Así se aprende troubleshooting, contando incidentes.

> [!TIP]
> Al terminar, vuelve al namespace `default`: `k config set-context --current --namespace=default`.

¿Te trabaste? Pregunta en el [hilo del día 20](https://github.com/codeanding/adviento-containers/discussions).
