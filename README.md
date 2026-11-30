# Adviento de Containers 2026

24 días de containers en español, del 1 al 24 de diciembre.

Cada día trae un concepto y un ejercicio de 10 a 15 minutos. Empezamos por lo que es de verdad un contenedor, un proceso con límites, y terminamos con un cluster de Kubernetes, Gateway API y containers en AWS.

No es un curso para quien nunca vio Docker, pero tampoco hace falta mucha experiencia. Si ya usas `docker run` y quieres entender qué pasa por debajo, o vas camino a la CKA, este reto es para ti. Y si quieres más, cada día tiene un **reto extra** que sí es un desafío.

Todo se puede hacer **gratis**.

## Cómo participar

1. Prepara tu entorno con el [Día 0](dias/00-prepara-tu-entorno/). Toma unos 15 minutos.
2. Cada día se abre un ejercicio nuevo en la carpeta [`dias/`](dias/).
3. Verifica tu ejercicio con el CLI `codeanding` y guarda tu avance en [adviento.codeanding.com](https://adviento.codeanding.com).
4. Comparte tu check-in en LinkedIn con `#AdvientoContainers`.

[![Open in GitHub Codespaces](https://github.com/codespaces/badge.svg)](https://codespaces.new/codeanding/adviento-containers)

## Calendario

| Día | Fecha | Tema |
|---|---|---|
| **Semana 1** | | **Fundamentos de contenedores** |
| 1 | mar 1 | Qué es un contenedor: namespaces, cgroups v2 y diferencias con una VM |
| 2 | mié 2 | Imágenes y capas: containerd, OCI y `crictl` |
| 3 | jue 3 | Un buen Dockerfile: multi-stage, caché y `.dockerignore` |
| 4 | vie 4 | Imágenes seguras: distroless, usuario no root, Trivy y SBOM |
| 5 | sáb 5 | Registros: Docker Hub y Amazon ECR, tags vs. digest |
| 6 | dom 6 | Reto: contenerizar tu propia app |
| **Semana 2** | | **Kubernetes básico** |
| 7 | lun 7 | Arquitectura de Kubernetes y un cluster multi-nodo con `kind` |
| 8 | mar 8 | Pods, `kubectl` imperativo, `--dry-run` y `kubectl explain` |
| 9 | mié 9 | Deployments: rolling updates y rollback |
| 10 | jue 10 | Services, DNS y NetworkPolicy |
| 11 | vie 11 | ConfigMaps y Secrets |
| 12 | sáb 12 | Namespaces, labels, ResourceQuota y LimitRange |
| 13 | dom 13 | Reto: desplegar tu app en `kind` |
| **Semana 3** | | **Kubernetes práctico** |
| 14 | lun 14 | DaemonSet, Job y CronJob |
| 15 | mar 15 | Requests, limits, QoS y scheduling |
| 16 | mié 16 | Volúmenes: PV, PVC y StorageClass |
| 17 | jue 17 | Gateway API, el reemplazo de Ingress |
| 18 | vie 18 | RBAC y ServiceAccounts |
| 19 | sáb 19 | Troubleshooting y probes |
| 20 | dom 20 | Reto: romper la app y arreglarla |
| **Semana 4** | | **Containers en AWS (opcional)** |
| 21 | lun 21 | ECS y Fargate |
| 22 | mar 22 | EKS y EKS Auto Mode |
| 23 | mié 23 | Escalado: HPA y Karpenter |
| 24 | jue 24 | Cierre: qué usar, Helm 4 y el camino a la CKA |

Los ejercicios usan **Kubernetes 1.37**, la misma versión de la CKA hoy. Aunque salga la 1.38 a mitad de mes, el reto se queda en la 1.37.

## Premio

Entre todas las personas que consigan la insignia (18 de los 24 días, hasta el 31 de diciembre), vamos a sortear un voucher para la certificación KCNA. El sorteo es el sábado 2 de enero de 2027. Los detalles están en [adviento.codeanding.com](https://adviento.codeanding.com/como-funciona#premio).

## Dudas

Abre un hilo en [Discussions](https://github.com/codeanding/adviento-containers/discussions). Hay uno por día.

## Apoya el Adviento

El reto es gratis y lo seguirá siendo. Si te sirvió y quieres ayudar con el premio y los costos de la plataforma, puedes aportar lo que quieras en [Ko-fi](https://ko-fi.com/julissarparco).

---

Hecho con cariño por Julissa (aka [@codeanding](https://codeanding.com)).
