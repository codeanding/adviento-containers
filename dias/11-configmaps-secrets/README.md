# Día 11: ConfigMaps y Secrets

Hoy vamos a sacar la configuración de la imagen, se la vamos a pasar a la app como variables de entorno y vas a ver por qué un Secret no es tan secreto como su nombre sugiere.

## El concepto

Una misma imagen debería servir tanto para desarrollo como para producción. Lo que cambia entre un entorno y otro (la versión que muestras, las URLs de otros servicios, las claves de una API) no debería quedar dentro de la imagen, porque tendrías que construir una imagen distinta para cada entorno. En Kubernetes esa configuración se guarda aparte, en un **ConfigMap** o en un **Secret**.

Los dos guardan pares `clave=valor`, y un Pod los puede usar de dos formas:

- Como **variables de entorno**. El contenedor las lee una sola vez, cuando arranca. Si después cambias el ConfigMap, el Pod que ya está corriendo no se entera.
- Como **volumen**. Cada clave se convierte en un archivo dentro de una carpeta del contenedor, y cuando cambias el ConfigMap, el kubelet actualiza esos archivos por su cuenta (con un poco de retraso).

Un Secret funciona casi igual que un ConfigMap, pero sus valores se guardan en base64. Ojo, que base64 es solo una forma de escribir datos, no un cifrado, así que cualquiera con permiso para leer el Secret lo puede decodificar. Además, por defecto Kubernetes guarda los Secrets en etcd sin cifrar. Lo vas a comprobar en el paso 4.

Por último, si un ConfigMap o un Secret no debería cambiar nunca, le puedes poner `immutable: true`. Así nadie lo modifica por error, y el kubelet deja de revisar si cambió, lo que le quita carga al cluster.

## Manos a la obra

**1. Crea la config y el secreto**

Hoy vamos a trabajar en el namespace `default`. Si el día 10 te dejó en `dia10`, vuelve con `k config set-context --current --namespace=default`.

```bash
k create configmap adviento-config --from-literal=APP_VERSION=v3-config --from-literal=PORT=8080
k create secret generic adviento-secret --from-literal=API_KEY=n0-es-cifrado
k get cm adviento-config -o yaml
k get secret adviento-secret -o jsonpath='{.data.API_KEY}' | base64 -d
```

- `k create configmap adviento-config` crea un ConfigMap. Cada `--from-literal=CLAVE=valor` agrega una clave, en este caso `APP_VERSION` y `PORT`.
- `k create secret generic adviento-secret` crea un Secret de tipo `Opaque`, el tipo genérico para guardar cualquier dato. Hay otros tipos, como `kubernetes.io/tls` para certificados, pero hoy usamos este.
- En la salida de `k get cm adviento-config -o yaml` vas a ver las dos claves en la sección `data`, en texto normal.
- `-o jsonpath='{.data.API_KEY}'` muestra solo el valor de `API_KEY` dentro del Secret, que está en base64. Con `| base64 -d` lo decodificamos, y en la salida aparece `n0-es-cifrado`. Como ves, no hizo falta ninguna clave para leerlo.

**2. Pásale la config a la app como variables**

```bash
k create deployment adviento-cfg --image=TU_USUARIO/adviento-app:v1 --port=8080
k set env deploy/adviento-cfg --from=configmap/adviento-config
k set env deploy/adviento-cfg --from=secret/adviento-secret
k set env deploy/adviento-cfg --list
k expose deploy adviento-cfg --port=80 --target-port=8080
```

Si tu imagen no corre en este cluster (`ErrImagePull`), usa la imagen de respaldo `ghcr.io/codeanding/adviento-app:v1`, igual que el día 9.

- `k create deployment adviento-cfg` crea un Deployment de 1 réplica con la app.
- `k set env deploy/adviento-cfg --from=configmap/adviento-config` agrega al template una variable de entorno por cada clave del ConfigMap. Con `--from=secret/adviento-secret` pasa lo mismo con el Secret.
- `k set env ... --list` muestra las variables del template y de dónde sale cada una.
- `k expose deploy adviento-cfg` crea un Service para poder probar la app por su nombre, como vimos ayer.

Si revisas el YAML con `k get deploy adviento-cfg -o yaml`, vas a ver que las variables no tienen el valor copiado. En su lugar tienen una referencia (`configMapKeyRef` o `secretKeyRef`) que el kubelet resuelve cuando arranca el contenedor.

Ahora prueba la app con un Pod temporal, como el de ayer:

```bash
k run q --rm -it --image=busybox:1.38 --restart=Never -- wget -qO- http://adviento-cfg
```

En la salida deberías ver `(v3-config)`, que es el valor que viene del ConfigMap.

**3. Cambia la config**

```bash
k patch cm adviento-config -p '{"data":{"APP_VERSION":"v4-config"}}'
k run q --rm -it --image=busybox:1.38 --restart=Never -- wget -qO- http://adviento-cfg
```

`k patch cm` cambia solo la clave `APP_VERSION` del ConfigMap, igual que hicimos con el Deployment el día 9.

Vas a ver que la app sigue mostrando `v3-config`, aunque esperes varios minutos. Esto pasa porque la variable se leyó cuando arrancó el contenedor y no se vuelve a leer. Para que la app vea el valor nuevo hay que recrear los Pods:

```bash
k rollout restart deploy/adviento-cfg
k rollout status deploy/adviento-cfg
k run q --rm -it --image=busybox:1.38 --restart=Never -- wget -qO- http://adviento-cfg
```

`k rollout restart` reemplaza los Pods del Deployment con un rolling update, aunque no hayas cambiado nada en el template. Ahora la salida de `wget` debería mostrar `(v4-config)`.

**4. Busca el secreto en etcd**

¿Recuerdas que etcd es la base de datos del cluster? Vamos a leer el Secret directamente desde ahí, sin pasar por el API server.

<!-- tabs -->
#### Codespaces o tu computador

```bash
k -n kube-system exec etcd-adviento-control-plane -- etcdctl \
  --endpoints=https://127.0.0.1:2379 \
  --cacert=/etc/kubernetes/pki/etcd/ca.crt \
  --cert=/etc/kubernetes/pki/etcd/server.crt \
  --key=/etc/kubernetes/pki/etcd/server.key \
  get /registry/secrets/default/adviento-secret --print-value-only | LC_ALL=C tr -c '[:print:]\n' '.'
```

#### Killercoda

El Pod de etcd se llama `etcd-controlplane`:

```bash
k -n kube-system exec etcd-controlplane -- etcdctl \
  --endpoints=https://127.0.0.1:2379 \
  --cacert=/etc/kubernetes/pki/etcd/ca.crt \
  --cert=/etc/kubernetes/pki/etcd/server.crt \
  --key=/etc/kubernetes/pki/etcd/server.key \
  get /registry/secrets/default/adviento-secret --print-value-only | LC_ALL=C tr -c '[:print:]\n' '.'
```
<!-- /tabs -->

- `k -n kube-system exec etcd-...` corre un comando dentro del Pod de etcd, que vive en el namespace `kube-system`.
- `etcdctl` es el cliente de etcd. etcd solo acepta conexiones con certificados, así que `--endpoints` le indica dónde está etcd y `--cacert`, `--cert` y `--key` le pasan los certificados que kubeadm dejó en el nodo.
- `get /registry/secrets/default/adviento-secret` lee la clave donde Kubernetes guarda ese Secret. Fíjate que la ruta incluye el namespace y el nombre.
- `--print-value-only` muestra solo el valor, y `tr` reemplaza por puntos los caracteres que no se pueden imprimir, porque Kubernetes guarda los objetos en un formato binario.

Entre los puntos vas a encontrar `n0-es-cifrado`, en texto plano. Cualquiera con acceso a etcd o a sus backups puede leer tus Secrets. Para evitarlo se activa el cifrado en reposo con `EncryptionConfiguration` (tema de la CKA), o se guardan los secretos en un gestor externo como AWS Secrets Manager.

**Verifica:**

```bash
codeanding verify 11
```

## Reto extra: cambiar la config sin reiniciar el Pod

Crea un Pod `lector` (`busybox:1.38`) que cada 5 segundos imprima el contenido de `/config/saludo.txt` y de `/config/API_KEY`. Los dos archivos tienen que estar en la misma carpeta, aunque uno viene de un ConfigMap y el otro de un Secret.

1. El saludo viene de un ConfigMap `adviento-saludo` creado a partir de un archivo `saludo.txt`. Puedes escribirle el texto que quieras, por ejemplo con `echo "Hola desde un ConfigMap" > saludo.txt`.
2. La clave viene del Secret `adviento-secret`, pero solo la clave `API_KEY`.
3. Cambia el saludo en el ConfigMap y logra que `k logs lector` muestre el texto nuevo sin que el Pod se reinicie (tiene que ser el mismo Pod, con `RESTARTS` en 0).

Pistas:
- Para juntar dos fuentes en una carpeta existe el volumen `projected`. Puedes revisarlo con `k explain pod.spec.volumes.projected.sources`.
- `k create configmap --from-file` usa el nombre del archivo como clave.
- El cambio no es instantáneo y puede tardar uno o dos minutos. Mientras esperas, revisa con `k exec lector -- ls -la /config` cómo lo hace el kubelet (fíjate en `..data`).
- Si montas el archivo con `subPath`, nunca se actualiza. Piensa por qué antes de usarlo.

> [!IMPORTANT]
> Para verificar este reto necesitas el CLI 0.3.10 o superior. Revisa tu versión con `codeanding version` y, si es anterior, vuelve a correr `curl -fsSL https://adviento.codeanding.com/instalar | sh`.

```bash
codeanding verify 11 --extra
```

## Para seguir aprendiendo

- [ConfigMaps](https://kubernetes.io/docs/concepts/configuration/configmap/)
- [Good practices for Kubernetes Secrets](https://kubernetes.io/docs/concepts/security/secrets-good-practices/)
