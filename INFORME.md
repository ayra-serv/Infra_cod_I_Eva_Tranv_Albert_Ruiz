# Informe Técnico — Evaluación Final Transversal

| | |
| :--- | :--- |
| **Asignatura** | AUY1103 — Infraestructura como Código I |
| **Evaluación** | Evaluación Final Transversal (ejecución práctica, 40%) |
| **Estudiante** | Albert Ruiz |
| **Docente** | Juan Carlos Aguirre Melo |
| **Fecha** | 15 de diciembre de 2026 |
| **Repositorio** | https://github.com/ayra-serv/Infra_cod_I_Eva_Tranv_Albert_Ruiz |
| **Plataforma** | AWS Academy Learner Lab (`us-east-1`, `us-west-2`) |

---

## 1. Resumen

Este informe documenta la ejecución y la optimización del proyecto Terraform desarrollado durante el semestre. El punto de partida es la Evaluación Parcial N° 3: una VPC con dos balanceadores de carga, instancias EC2 y una base de datos RDS MySQL, gobernada por ambientes.

Sobre esa base se implementó lo siguiente:

- **Ítem I:** ejecución completa del script, incorporación de nuevos objetos (Secrets Manager, SSM Parameter Store y alarma CloudWatch con SNS) y verificación de los recursos.
- **Ítem II:** tamaños de instancia parametrizados, cuatro ambientes (dev, qa, staging y prod), región parametrizada por ambiente y políticas de seguridad parametrizadas.
- **Gestión del estado:** backend remoto en S3 con versionado, cifrado y bloqueo, más un procedimiento reproducible de detección y corrección de drift.
- **Automatización:** scripts PowerShell que ejecutan el ciclo de vida completo (init → plan → apply → verificación → destroy) y guardan evidencia de cada paso.

---

## 2. Objetivos

**General:** demostrar la implementación y la gestión de infraestructura en AWS con Terraform, controlando su ciclo de vida completo y resolviendo los problemas que surjan durante el despliegue.

**Específicos:**
1. Ejecutar el script Terraform base y verificar los recursos desplegados.
2. Incorporar nuevos objetos de infraestructura sin afectar los existentes.
3. Parametrizar tamaños de instancia, regiones y políticas de seguridad.
4. Soportar cuatro ambientes aislados desde una única base de código.
5. Almacenar el estado en un backend remoto y corregir discrepancias (drift).
6. Respetar las restricciones de servicio y de presupuesto del Learner Lab.

---

## 3. Arquitectura de la solución

```mermaid
flowchart TD
    User["Cliente / Navegador"] -->|"HTTP :80"| ALB_Web["ALB Web"]
    User -->|"HTTP :80"| ALB_API["ALB API"]
    subgraph VPC ["VPC por ambiente (terraform-aws-modules/vpc/aws)"]
        ALB_Web --> EC2_Web["EC2 sitio estático"]
        ALB_API --> EC2_Back["EC2 backends 1..N"]
        EC2_Back -->|"MySQL :3306"| RDS["RDS MySQL 8.0"]
        NAT["NAT Gateway (solo prod)"]
    end
    RDS -.-> SM["Secrets Manager: credenciales BD"]
    SSM["SSM Parameter: manifiesto"]
    State[("S3 tfstate: versionado, cifrado, lockfile")]
```

| Capa | Recursos | Implementación |
| :--- | :--- | :--- |
| Red | VPC, subredes públicas, privadas y de datos, IGW, NAT condicional, tablas de ruteo | Módulo del registro público `terraform-aws-modules/vpc/aws ~> 5.8` |
| Seguridad | Security Groups de ALB (web y api), EC2 (web y api) y RDS | `for_each` + bloques `dynamic` alimentados por variables |
| Cómputo | 1 EC2 web + N EC2 backend (Amazon Linux 2023, IMDSv2) | Módulo local `modules/servidor` reutilizado dos veces |
| Balanceo | 2 Application Load Balancers, target groups, listeners | `alb.tf`, registro de backends con `for_each` |
| Datos | RDS MySQL 8.0 con backups, snapshot final y protección de borrado | `database.tf` |
| Objetos nuevos | Secreto de credenciales de la BD, manifiesto en SSM Parameter Store, alarma CloudWatch + tópico SNS | `nuevos_objetos.tf` |
| Estado | Bucket S3 con versionado, cifrado y acceso público bloqueado | `scripts/01-backend.ps1` + `backend "s3"` |

---

## 4. Restricciones del entorno (Learner Lab)

Antes de diseñar los cambios se revisó la documentación del Learner Lab. Cada restricción quedó resuelta en el código:

| Restricción del laboratorio | Riesgo | Solución implementada |
| :--- | :--- | :--- |
| Solo `us-east-1` y `us-west-2` | Error de acceso en otras regiones | `validation` en `var.region` |
| EC2 de nano a large; RDS de micro a medium | Instancias terminadas por el lab | `validation` con `regex()` en `var.tipos_instancia` |
| Máximo 9 EC2 corriendo por región; con 20 o más la cuenta se desactiva y se borra | Pérdida total de la cuenta | `cantidad_backends` entre 1 y 4; ambientes repartidos en dos regiones; `02-desplegar.ps1` cancela el apply si se superaría el límite |
| No se pueden crear roles IAM | Fallo del apply | Uso del perfil existente `LabInstanceProfile`; los objetos nuevos no requieren IAM |
| Presupuesto de USD 50 | Cuenta desactivada | NAT Gateway y Multi-AZ solo en prod; destrucción de los ambientes al terminar |
| Credenciales temporales por sesión | Fallos de autenticación a mitad del trabajo | `00-verificar-entorno.ps1` valida las credenciales con `sts get-caller-identity` antes de operar |

---

## 5. Ítem I — Ejecución del script Terraform

### 5.1 Procedimiento

| Paso | Acción | Comando / script |
| :---: | :--- | :--- |
| 1 | Iniciar la consola de AWS Academy y cargar credenciales | Start Lab → AWS Details → `%USERPROFILE%\.aws\credentials` |
| 2 | Clonar el repositorio | `git clone https://github.com/ayra-serv/Infra_cod_I_Eva_Tranv_Albert_Ruiz.git` |
| 3 | Configurar variables | `env/dev.tfvars` (ambiente, región, tamaños, seguridad) y `backend.hcl` |
| 4 | Ejecutar el script | `.\scripts\levantar.ps1 -Ambiente dev` |
| 5 | Incorporar nuevos objetos | `incorporar_objetos_nuevos = true` → `.\scripts\02-desplegar.ps1 -Ambiente dev` |
| 6 | Verificar recursos | `.\scripts\03-verificar.ps1 -Ambiente dev` + consola AWS |

### 5.2 Comandos clave de Terraform utilizados

| Comando | Función en el ciclo de vida |
| :--- | :--- |
| `terraform init -backend-config=backend.hcl` | Descarga providers y módulos y conecta el backend remoto S3 |
| `terraform workspace select -or-create <amb>` | Aísla el estado de cada ambiente (`env:/<amb>/...` en el bucket) |
| `terraform fmt -check -recursive` | Verifica el formato estándar del código |
| `terraform validate` | Valida sintaxis, tipos y referencias sin contactar a AWS |
| `terraform plan -var-file=env/<amb>.tfvars -out=tfplan` | Calcula el diff entre el código, el estado y la nube, y lo guarda |
| `terraform apply tfplan` | Aplica exactamente el plan revisado |
| `terraform output` / `terraform state list` | Expone los resultados y lista los recursos administrados |
| `terraform plan -refresh-only` | Detecta discrepancias entre el estado y la infraestructura real |
| `terraform destroy -var-file=env/<amb>.tfvars` | Desmantela el ambiente y cierra el ciclo de vida |

### 5.3 Incorporación de nuevos objetos

Se agregaron tres objetos que aportan valor a la arquitectura y que funcionan dentro de las restricciones del lab:

1. **Secreto en AWS Secrets Manager** (`aws_secretsmanager_secret` + `_version`). Guarda host, puerto, base de datos, usuario y contraseña de RDS en formato JSON (`jsonencode()`). Antes, la contraseña solo existía en el output de Terraform. Se usa `recovery_window_in_days = 0` para permitir ciclos de destroy y apply en el lab sin conflictos de nombre.
2. **Parámetro en SSM Parameter Store** (`/<prefijo>/manifiesto`). Contiene un manifiesto JSON del despliegue (ambiente, región, zonas, tamaños, URLs y reglas) que sirve como evidencia verificable con `aws ssm get-parameter`.
3. **Monitoreo**: tópico SNS y alarma CloudWatch sobre `UnHealthyHostCount` del target group de la API. Avisa cuando un backend deja de responder a los health checks.

> En el diseño original el manifiesto iba en un bucket S3. Se reemplazó por SSM porque el Learner Lab no permite administrar `aws_s3_bucket` con el provider AWS 6.x (incidencia 8).

Todos se activan con la variable `incorporar_objetos_nuevos`. Así, el `plan` muestra solo adiciones (`+`), lo que demuestra que se incorporan sin modificar ni recrear los recursos existentes.

### 5.4 Resultados de la ejecución

> Completar durante la evaluación con la salida guardada en `evidencias/` y las capturas de la consola.

| Verificación | Esperado | Resultado |
| :--- | :--- | :--- |
| `terraform validate` | `Success! The configuration is valid.` | |
| `plan` dev (sin objetos nuevos) | Recursos a crear, 0 a cambiar, 0 a destruir | |
| `apply` dev | `Apply complete!` | |
| ALB web responde | HTTP 200, portal con ambiente DEV | |
| ALB API balancea | Respuestas de distintas `instance_id` | |
| EC2 en consola | 1 web + 2 backend, `t3.micro`, 2 zonas | |
| RDS en consola | `db.t3.micro`, disponible, sin Multi-AZ | |
| `plan` con objetos nuevos | Solo adiciones (`+`), 0 a cambiar, 0 a destruir | |
| Secrets Manager, SSM y CloudWatch | Secreto creado, manifiesto legible y alarma en estado OK | |

---

## 6. Ítem II — Modificación y optimización del script

### 6.1 Parametrización de tamaños de instancia

**Situación inicial:** la variable `tipo_instancia` existía pero **ningún recurso la usaba**. El tamaño salía de un mapa fijo en `locals.tf` y la RDS tenía `db.t3.micro` escrito directamente en el recurso.

**Solución:**

```hcl
variable "tipos_instancia" {
  type = object({ web = string, backend = string, base_datos = string })
  validation {
    condition = alltrue([for capa in ["web", "backend"] :
      can(regex("^t[23]\\.(nano|micro|small|medium|large)$", var.tipos_instancia[capa]))])
    error_message = "Los tipos EC2 deben ser t2/t3 entre nano y large (límite del Learner Lab)."
  }
}
```

- Cada capa (web, backend, base de datos) tiene su propio tamaño, definido en cada `tfvars`.
- Los tipos elegidos alimentan `data "aws_ec2_instance_type_offerings"` con `for_each`. Así se usan solo las zonas que ofrecen **todos** los tipos (`alltrue()`), algo crítico al cambiar de región.
- Una precondition impide instancias micro o nano en prod (`anytrue()`).

### 6.2 Cuatro ambientes de despliegue

Se agregó **staging** a la validación, al mapa de políticas y como `env/staging.tfvars`. Cada ambiente tiene su workspace y su estado propio en el backend. Una precondition impide aplicar un `tfvars` sobre el workspace equivocado.

| Parámetro | dev | qa | staging | prod |
| :--- | :---: | :---: | :---: | :---: |
| Región | us-east-1 | us-east-1 | us-west-2 | us-west-2 |
| VPC | 10.0.0.0/16 | 10.10.0.0/16 | 10.30.0.0/16 | 10.20.0.0/16 |
| Zonas | 2 | 2 | 2 | 3 |
| EC2 web / backend | t3.micro / t3.micro | t3.micro / t3.micro | t3.micro / t3.small | t3.small / t3.small |
| Backends | 2 | 3 | 3 | 4 |
| RDS | db.t3.micro | db.t3.micro | db.t3.micro | db.t3.small |
| Multi-AZ / protección borrado / NAT | no | no | no | **sí** |
| Backups (días) / snapshot final | 1 / no | 3 / sí | 3 / no | 7 / sí |
| Ingreso público / SSH | 80 / IP ejecutor | 80 / no | 80 / no | 80, 443 / no |
| **EC2 totales** | **3** | **4** | **4** | **5** |

Lo que distingue a cada ambiente por política (Multi-AZ, protección y NAT) se resuelve con `lookup()` sobre `local.politicas_ambiente`. Lo que es tamaño, región o seguridad viene del `tfvars`.

### 6.3 Parametrización de regiones

`var.region` se define en cada `tfvars` y alimenta al provider. Dev y qa quedan en `us-east-1`, y staging y prod en `us-west-2`. Esta distribución cumple dos objetivos:
- Demostrar que la misma base de código despliega en otra región sin cambios: la AMI y las zonas se resuelven con data sources en cada región.
- Respetar el límite de 9 EC2 por región: dev+qa suman 7 y staging+prod suman 9.

### 6.4 Parametrización de políticas de seguridad

**Situación inicial:** cuatro Security Groups casi idénticos, con las reglas escritas en el código y la lista de reglas fija en `locals.tf`.

**Solución:**

```hcl
variable "reglas_ingreso_publico" {
  type = list(object({
    descripcion = string
    puerto      = number
    protocolo   = optional(string, "tcp")
    cidr_blocks = list(string)
  }))
}
variable "habilitar_ssh_admin" { type = bool }
variable "cidrs_admin"         { type = list(string) }   # vacío = IP detectada
```

- Los SG de ALB y de EC2 se **refactorizaron a `for_each = toset(["web", "api"])`**, lo que elimina código duplicado. Las reglas se generan con bloques `dynamic` desde la variable.
- Las validaciones verifican el rango de puertos y que cada CIDR sea válido (`flatten()` + `cidrhost()`).
- El SSH solo existe si `habilitar_ssh_admin = true` y se restringe a `cidrs_admin` o a la IP pública del ejecutor (`coalescelist()`).

### 6.5 Re-ejecución y verificación

> Completar durante la evaluación.

| Verificación | Esperado | Resultado |
| :--- | :--- | :--- |
| `plan -SoloPlan` qa | 4 EC2 `t3.micro` en us-east-1, solo puerto 80 | |
| `plan -SoloPlan` prod | 5 EC2 `t3.small`, 3 zonas, NAT, Multi-AZ, puertos 80/443, en us-west-2 | |
| `apply` staging | Despliegue en us-west-2, backends `t3.small` | |
| Precondition prod | Rechaza `t3.micro` en prod | |
| Validación de región | Rechaza una región distinta de us-east-1 / us-west-2 | |

---

## 7. Backend remoto y consistencia del estado

### 7.1 Configuración del backend (IE2.3.1)

El estado se almacena en S3 en lugar de un archivo local. Esto evita perder el estado (como ocurrió con la carpeta de la EP3, que no conservó el `tfstate`), permite trabajar desde cualquier equipo del laboratorio y protege la consistencia.

| Característica | Implementación | Propósito |
| :--- | :--- | :--- |
| Bucket dedicado | `scripts/01-backend.ps1` (AWS CLI), nombre con sufijo aleatorio | Nombre global único sin exponer el Account ID |
| Versionado | `aws_s3_bucket_versioning` | Recuperar versiones anteriores del estado |
| Cifrado | SSE AES256 | El estado contiene contraseñas y ARNs |
| Acceso público bloqueado | `aws_s3_bucket_public_access_block` | Evitar la exposición del estado |
| Bloqueo de estado | `use_lockfile = true` (Terraform >= 1.10) | Impedir dos `apply` simultáneos sobre el mismo estado |
| Configuración parcial | `backend "s3" {}` + `backend.hcl` | El bloque backend no admite variables |
| Aislamiento por ambiente | Workspaces → `env:/<amb>/plataforma/terraform.tfstate` | Un estado independiente por ambiente |

El bucket se crea fuera del proyecto con AWS CLI (`scripts/01-backend.ps1`), por dos razones:
- El backend no puede administrar el bucket que lo contiene (dependencia circular).
- En el Learner Lab, Terraform no puede administrar recursos `aws_s3_bucket` (incidencia 8).

El script es idempotente: si el bucket ya existe, solo vuelve a asegurar el versionado, el cifrado y el bloqueo público.

### 7.2 Detección y corrección de discrepancias (IE2.3.2)

`scripts/04-drift.ps1` reproduce un cambio manual típico de un operador y su corrección:

| Paso | Acción | Resultado esperado |
| :---: | :--- | :--- |
| 1 | `plan -detailed-exitcode` | Código 0: sin cambios |
| 2 | Cambio fuera de Terraform: abrir RDP 3389 a `0.0.0.0/0` en el SG web y alterar tags de la EC2 | Infraestructura distinta del código |
| 3 | `plan -refresh-only` | Terraform informa los atributos modificados fuera de Terraform |
| 4 | `plan -detailed-exitcode` | Código 2: propone eliminar la regla 3389 y restaurar los tags |
| 5 | `apply` | Corrige la infraestructura al estado declarado |
| 6 | `plan -detailed-exitcode` | Código 0: consistente nuevamente |

> Resultado (completar): __________________________________________

---

## 8. Módulos del registro público (IL4.1)

| Módulo | Versión | Justificación |
| :--- | :--- | :--- |
| `terraform-aws-modules/vpc/aws` | `~> 5.8` | Módulo verificado, con mantenimiento activo y ampliamente adoptado. Abstrae más de 20 recursos de red en un bloque. Admite NAT condicional (`enable_nat_gateway`) y crea el grupo de subredes RDS. La versión está acotada y bloqueada en `.terraform.lock.hcl` para despliegues reproducibles. |

**Criterios de selección:** publicador verificado, documentación de entradas y salidas, frecuencia de releases, compatibilidad con el provider AWS v6 y ajuste exacto a la necesidad (VPC multi-AZ con subredes de datos).

El módulo local `modules/servidor` complementa al del registro: encapsula la creación de EC2 con IMDSv2 obligatorio, `user_data` y distribución entre subredes, y se reutiliza para la capa web y para los backends.

---

## 9. Funciones internas de Terraform (IE5.2)

| Problema | Funciones | Archivo |
| :--- | :--- | :--- |
| Nombres estandarizados y de 32 caracteres para ALB/TG | `format`, `lower`, `replace`, `trimspace`, `substr` | `locals.tf` |
| Etiquetado centralizado | `merge`, `upper`, `title`, `join` | `locals.tf` |
| Política por ambiente con valor por defecto | `lookup` | `locals.tf` |
| Zonas que ofrecen todos los tipos elegidos | `distinct`, `alltrue`, `contains`, `slice`, `sort` | `locals.tf`, `data.tf` |
| Subredes calculadas desde el CIDR | `cidrsubnet`, `range`, `cidrnetmask` | `locals.tf`, `outputs.tf` |
| Validación de reglas de seguridad | `alltrue`, `flatten`, `can`, `cidrhost` | `variables.tf` |
| SSH restringido a la IP del ejecutor | `coalescelist`, `chomp`, `format`, `try` | `locals.tf` |
| Política de prod sin micro/nano | `anytrue`, `regex` | `network.tf` |
| Scripts de arranque y documentos JSON | `templatefile`, `jsonencode` | `compute.tf`, `nuevos_objetos.tf` |

---

## 10. Depuración y resolución de incidencias (IL3.3)

Durante la revisión del proyecto base para esta evaluación se detectaron y corrigieron los siguientes problemas:

| # | Problema detectado | Diagnóstico | Corrección |
| :---: | :--- | :--- | :--- |
| 1 | `var.tipo_instancia` declarada pero sin uso | Revisión de referencias: el tamaño salía de `local.config` y la variable era código muerto | Reemplazo por `var.tipos_instancia` (objeto por capa) usado en EC2 y RDS |
| 2 | Filtro de zonas solo verificaba un tipo cualquiera | `contains(locations, az)` sobre una lista con varios tipos aceptaba zonas que ofrecían solo uno | Un data source por tipo (`for_each`) y `alltrue()` sobre todos |
| 3 | Sin backend remoto: el estado de la EP3 se perdió | La carpeta de la EP3 no conservaba ningún `tfstate`; los recursos que siguieran vivos en AWS quedaban sin administrar | Backend S3 versionado y cifrado, con bloqueo |
| 4 | Riesgo de superar 9 EC2 por región | Con 4 ambientes en `us-east-1` se llegaría a unas 16 instancias | Ambientes repartidos en dos regiones y control previo en el script de despliegue |
| 5 | `destroy` de prod imposible con `deletion_protection` | La protección de RDS bloquea el borrado y `prevent_destroy` no admite variables | Variable `forzar_desproteccion` aplicada de forma controlada por `05-destruir.ps1` |
| 6 | Scripts `user_data` podían corromperse al clonar en Windows | Git convierte LF→CRLF y `bash` falla con `\r` | `.gitattributes` fuerza LF en `*.tftpl`, `*.tf` y `*.sh` |
| 7 | Datos sensibles en evidencias de la EP3 | Una captura contenía credenciales de AWS y los documentos tenían RUT y Account ID | Evidencias excluidas del repositorio (`.gitignore`) y datos personales eliminados |
| 8 | `apply` del bucket S3 falló con `AccessDenied` en `s3:GetBucketObjectLockConfiguration` | El mensaje indica *explicit deny in a service control policy*: una SCP del Learner Lab niega esa lectura, y el provider AWS 6.x la realiza después de crear cualquier `aws_s3_bucket`. El bucket sí se creó, pero Terraform no pudo leerlo. Se comprobó con AWS CLI que versionado, cifrado y bloqueo público sí están permitidos | Bucket del estado creado y configurado con AWS CLI en `01-backend.ps1` (reutilizando el ya creado). El objeto nuevo basado en S3 se reemplazó por SSM Parameter Store, y se agregó una alarma CloudWatch con SNS |

**Técnicas utilizadas:** `terraform validate` y `fmt`, lectura de mensajes de `validation` y `precondition`, `plan -detailed-exitcode`, `plan -refresh-only`, `terraform console` para evaluar expresiones y `TF_LOG=DEBUG` para errores del provider.

El historial de incidencias de la EP3 se conserva en `BITACORA_DEPURACION.md`.

> Incidencias durante la evaluación (completar):
>
> | # | Error observado | Causa | Corrección |
> | :---: | :--- | :--- | :--- |
> | | | | |

---

## 11. Ciclo de vida completo (IL2.1)

```mermaid
flowchart LR
    A["init + backend"] --> B["workspace"] --> C["fmt + validate"] --> D["plan -out"] --> E["apply"]
    E --> F["verificar"] --> G["modificar código/tfvars"] --> D
    F --> H["drift: refresh-only + apply"] --> F
    F --> I["destroy"]
```

| Etapa | Evidencia (`evidencias/`) |
| :--- | :--- |
| Aprovisionamiento | `*_dev_plan.txt`, `*_dev_apply.txt`, `*_dev_output.txt` |
| Actualización (objetos nuevos) | `*_dev_plan.txt` (solo `+`), `*_dev_apply.txt` |
| Verificación | `*_dev_verificar-output.txt`, `*_dev_state-list.txt` |
| Corrección de drift | `*_dev_drift.txt` |
| Desmantelamiento | `*_dev_destroy.txt`, `*_staging_destroy.txt` |

---

## 12. Conclusiones

- Gracias a la parametrización, la misma base de código despliega cuatro ambientes en dos regiones, con tamaños y políticas distintas, sin duplicar recursos. Las diferencias viven en los `tfvars`, no en el código.
- El backend remoto en S3 resuelve la principal debilidad del proyecto base: el estado ya no depende de un equipo. Además queda versionado, cifrado y protegido contra ejecuciones concurrentes.
- Las validaciones y preconditions convierten las restricciones del Learner Lab y las políticas corporativas en errores tempranos durante el `plan`, antes de que AWS rechace o termine recursos.
- La refactorización de los Security Groups con `for_each` y `dynamic` redujo la duplicación y dejó la política de seguridad declarada como dato.
- La automatización con scripts hace el ciclo de vida reproducible y deja evidencia trazable de cada operación.

---

## Anexo A — Estructura del repositorio

```
├── env/                  # dev.tfvars, qa.tfvars, staging.tfvars, prod.tfvars
├── modules/servidor/     # Módulo local de EC2
├── scripts/              # 00..06 + levantar.ps1 (01 crea el bucket del estado)
├── templates/            # user_data (templatefile)
├── versions.tf  variables.tf  locals.tf  data.tf
├── network.tf  compute.tf  alb.tf  database.tf
├── nuevos_objetos.tf  outputs.tf
├── README.md             # Guía de uso
├── INFORME.md            # Este informe
└── BITACORA_DEPURACION.md
```

## Anexo B — Capturas a adjuntar

1. Learner Lab iniciado (sin mostrar credenciales).
2. Salida de `terraform apply` con `Apply complete!`.
3. Portal web a través del ALB (badge del ambiente).
4. Consola EC2 filtrada por tag `Environment`.
5. Consola de Load Balancers y target groups *healthy*.
6. Consola RDS.
7. Secrets Manager, parámetro SSM del manifiesto y alarma CloudWatch.
8. Bucket del estado con las rutas `env:/dev/...` y `env:/staging/...`.
9. Demostración de drift (`plan -refresh-only` y corrección).
10. `terraform destroy` finalizado.
