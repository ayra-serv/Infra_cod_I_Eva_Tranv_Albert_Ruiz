# Evaluación Final Transversal - Infraestructura como Código I (AUY1103)

**Ponderación:** 40% · **Modalidad:** ejecución práctica individual  
**Institución:** Duoc UC - Escuela de Informática y Telecomunicaciones  
**Ambiente de ejecución:** AWS Academy Learner Lab (`us-east-1` y `us-west-2`)  
**Responsable:** Albert Ruiz  
**Base:** proyecto Terraform de la Evaluación Parcial N° 3 (ver historial de commits)  
**Informe técnico:** [INFORME.md](INFORME.md)  
**Wiki:** [github.com/ayra-serv/Infra_cod_I_Eva_Tranv_Albert_Ruiz/wiki](https://github.com/ayra-serv/Infra_cod_I_Eva_Tranv_Albert_Ruiz/wiki)

---

## 1. Arquitectura

```mermaid
flowchart TD
    User["Cliente / Navegador"] -->|"HTTP :80"| ALB_Web["ALB Web"]
    User -->|"HTTP :80"| ALB_API["ALB API"]
    subgraph VPC ["VPC por ambiente (módulo terraform-aws-modules/vpc/aws)"]
        ALB_Web --> EC2_Web["EC2 sitio estático (módulo local servidor)"]
        ALB_API --> EC2_Back["EC2 backends 1..N (módulo local servidor)"]
        EC2_Back -->|"MySQL :3306"| RDS["RDS MySQL 8.0"]
        NAT["NAT Gateway (solo prod)"]
    end
    RDS -.->|"credenciales"| SM["Secrets Manager (objeto nuevo)"]
    SSM["SSM Parameter Store: manifiesto (objeto nuevo)"]
    State[("Bucket S3 tfstate\nversionado + cifrado + lockfile")] -.->|"backend remoto"| VPC
```

| Archivo | Contenido |
| :--- | :--- |
| `versions.tf` | Providers y **backend S3** (configuración parcial en `backend.hcl`) |
| `variables.tf` | Variables con validaciones (ambiente, región, tamaños, políticas de seguridad) |
| `locals.tf` | Nombres, tags, política por ambiente, cálculo de zonas y subredes |
| `data.tf` | Data sources: AMI, zonas, oferta de tipos EC2 por zona, IP del ejecutor |
| `network.tf` | Guardas (preconditions), **módulo VPC del registro público**, Security Groups |
| `compute.tf` | Instancias EC2 con el módulo local `modules/servidor` |
| `alb.tf` | Dos Application Load Balancers, target groups y listeners |
| `database.tf` | RDS MySQL con persistencia por snapshot |
| `nuevos_objetos.tf` | **Objetos nuevos (Ítem I paso 5):** Secrets Manager, SSM Parameter, alarma CloudWatch + SNS |
| `outputs.tf` | URLs, IDs, tamaños, políticas aplicadas y resumen |
| `env/*.tfvars` | **Un archivo por ambiente:** dev, qa, staging, prod |
| `backend.hcl` | Configuración parcial del backend S3 (bucket, key, región, lockfile) |
| `scripts/` | Scripts PowerShell para levantar, verificar, demostrar drift y destruir |

---

## 2. Cambios para la Evaluación Final (Ítem II y rúbrica)

| Requerimiento | Implementación |
| :--- | :--- |
| **Parametrizar tamaños de instancia** | Variable `tipos_instancia = { web, backend, base_datos }` y `cantidad_backends`, definidas en cada `env/<ambiente>.tfvars`. Validación con `alltrue()` + `regex()` según los tipos que permite el Learner Lab. Los tipos elegidos alimentan el data source `aws_ec2_instance_type_offerings` (con `for_each`) para usar solo zonas que los ofrecen. |
| **Cuatro ambientes: dev, qa, staging, prod** | `validation` de `environment`, mapa `local.politicas_ambiente` y archivo `env/staging.tfvars`. Cada ambiente usa su **workspace** y su propio estado en el backend. Precondition: workspace = ambiente. |
| **Parametrizar regiones** | `region` por tfvars: dev y qa en `us-east-1`, staging y prod en `us-west-2`. La AMI y las zonas se resuelven por región con data sources. |
| **Parametrizar políticas de seguridad** | `reglas_ingreso_publico` (`list(object)` con puerto, protocolo y CIDR validados con `cidrhost()`), `habilitar_ssh_admin` y `cidrs_admin`. Los Security Groups repetidos se refactorizaron a `for_each` (web/api) con bloques `dynamic`. |
| **Backend remoto (IE2.3.1)** | Bucket S3 creado por `scripts/01-backend.ps1` (AWS CLI) con versionado, cifrado AES256 y bloqueo público. Bloqueo de estado nativo con `use_lockfile = true` (Terraform >= 1.10). |
| **Corrección de discrepancias (IE2.3.2)** | `scripts/04-drift.ps1`: cambio manual, `plan -refresh-only`, `apply` de corrección y plan final limpio. |
| **Nuevos objetos (Ítem I paso 5)** | `incorporar_objetos_nuevos = true` agrega el secreto de la BD (`jsonencode()`), el manifiesto del despliegue en SSM Parameter Store y una alarma CloudWatch de backends no saludables con tópico SNS. Ninguno crea roles IAM ni `aws_s3_bucket`, porque el lab no los permite (ver la incidencia 8 en INFORME.md). |

### Matriz por ambiente

| Parámetro | dev | qa | staging | prod |
| :--- | :---: | :---: | :---: | :---: |
| Región | us-east-1 | us-east-1 | us-west-2 | us-west-2 |
| VPC | 10.0.0.0/16 | 10.10.0.0/16 | 10.30.0.0/16 | 10.20.0.0/16 |
| Zonas | 2 | 2 | 2 | 3 |
| EC2 web / backend | t3.micro / t3.micro | t3.micro / t3.micro | t3.micro / t3.small | t3.small / t3.small |
| Cantidad backends | 2 | 3 | 3 | 4 |
| RDS | db.t3.micro | db.t3.micro | db.t3.micro | db.t3.small |
| Multi-AZ / protección borrado | no / no | no / no | no / no | **sí / sí** |
| NAT Gateway | no | no | no | **sí** |
| Backups (días) | 1 | 3 | 3 | 7 |
| Snapshot final al destruir | no | sí | no | sí |
| Ingreso público ALB | 80 | 80 | 80 | 80, 443 |
| SSH administrativo | IP del ejecutor | no | no | no |
| **EC2 totales** | **3** | **4** | **4** | **5** |

Con esta distribución cada región queda en un máximo de 9 EC2 (dev+qa = 7, staging+prod = 9), que es el límite del Learner Lab.

---

## 3. Cómo levantar la infraestructura

### Requisitos
- Terraform >= 1.10, AWS CLI v2, Git y Windows PowerShell 5.1 o superior.
- Credenciales del Learner Lab: **Start Lab → AWS Details → AWS CLI: Show**, copiar el bloque `[default]` en `%USERPROFILE%\.aws\credentials`.

```powershell
git clone https://github.com/ayra-serv/Infra_cod_I_Eva_Tranv_Albert_Ruiz.git
cd Infra_cod_I_Eva_Tranv_Albert_Ruiz
Set-ExecutionPolicy -Scope Process Bypass
```

### Un solo comando

```powershell
.\scripts\levantar.ps1 -Ambiente dev
```

### Paso a paso

| Script | Qué hace |
| :--- | :--- |
| `00-verificar-entorno.ps1` | Herramientas, credenciales (`sts get-caller-identity`) y EC2 corriendo por región |
| `01-backend.ps1` | Crea el bucket de estado si no existe y genera `backend.hcl` |
| `02-desplegar.ps1 -Ambiente X [-SoloPlan]` | `init` con backend → `workspace select -or-create` → `fmt` → `validate` → `plan -out` → control del límite de EC2 → `apply` |
| `03-verificar.ps1 -Ambiente X` | Outputs, `state list`, HTTP 200 en los ALB con balanceo, EC2 y RDS por AWS CLI, objetos nuevos |
| `04-drift.ps1 -Ambiente X [-SinPausas]` | Demostración guiada de drift y su corrección |
| `05-destruir.ps1 -Ambiente X` | `destroy`. En prod, primero desactiva `deletion_protection` de forma controlada |
| `06-capturas.ps1 -Ambiente X` | Capturas PNG en alta resolución (2×) de variables, plan, apply, outputs, state, verificación, drift y portal, con el Account ID y la IP enmascarados → `capturas/<ambiente>/` |
| `07-status.ps1 -Ambiente X` | Status del despliegue: versión, backend, workspaces, estado remoto, `state list`, `plan` sin cambios, outputs, recursos en AWS etiquetados por Terraform y cronología de comandos (después: `06-capturas.ps1`) |

Toda la salida queda en `evidencias/` (excluida de Git porque contiene ARNs e IDs de la cuenta).

### Comandos equivalentes sin scripts

```powershell
terraform init -backend-config=backend.hcl
terraform workspace select -or-create dev
terraform fmt -check -recursive
terraform validate
terraform plan  -var-file=env/dev.tfvars -out=tfplan-dev
terraform apply tfplan-dev
terraform output
terraform state list
terraform plan  -var-file=env/dev.tfvars -refresh-only   # detectar drift
terraform destroy -var-file=env/dev.tfvars
```

### Guion sugerido para la evaluación
> Antes de empezar, verifique que `incorporar_objetos_nuevos = false` en `env/dev.tfvars`, para que el paso 2 muestre la incorporación de los objetos nuevos.

1. **Ítem I:** `levantar.ps1 -Ambiente dev` → mostrar outputs, navegador y consola AWS.
2. **Nuevos objetos:** `incorporar_objetos_nuevos = true` en `env/dev.tfvars` → `02-desplegar.ps1 -Ambiente dev` (el plan muestra solo las adiciones) → `03-verificar.ps1 -Ambiente dev`.
3. **Drift:** `04-drift.ps1 -Ambiente dev`.
4. **Ítem II:** `02-desplegar.ps1 -Ambiente qa -SoloPlan` y `-Ambiente prod -SoloPlan` para comparar tamaños, regiones y políticas. Después `02-desplegar.ps1 -Ambiente staging` para demostrar el despliegue real en `us-west-2`.
5. **Cierre del ciclo de vida:** `05-destruir.ps1` en staging y dev.

---

## 4. Justificación del módulo del registro público

Se utiliza `terraform-aws-modules/vpc/aws` (`~> 5.8`) porque:
- Es un módulo **verificado** publicado por la organización `terraform-aws-modules`, con mantenimiento activo y millones de descargas.
- Abstrae una VPC completa (subredes públicas, privadas y de base de datos, tablas de ruteo, IGW, NAT y grupo de subredes RDS) en un bloque parametrizable. Sin el módulo serían más de 20 recursos manuales.
- Admite NAT condicional (`enable_nat_gateway`), lo que permite activarlo solo en prod para cuidar el presupuesto del lab.
- La versión está acotada con `~> 5.8` y bloqueada en `.terraform.lock.hcl` para despliegues reproducibles.

El módulo local `modules/servidor` encapsula la creación homogénea de EC2 (IMDSv2 obligatorio, `user_data`, distribución entre subredes con `element()`) y se reutiliza para la capa web y para los backends.

---

## 5. Funciones internas de Terraform utilizadas

| Categoría | Funciones | Uso |
| :--- | :--- | :--- |
| Cadenas | `format`, `lower`, `upper`, `title`, `replace`, `trimspace`, `substr`, `join`, `chomp` | Prefijos, nombres de 32 caracteres en ALB y TG, tags, IP del ejecutor |
| Colecciones | `merge`, `lookup`, `contains`, `slice`, `sort`, `element`, `toset`, `length`, `distinct`, `flatten`, `coalescelist`, `alltrue`, `anytrue`, `range` | Tags, política por ambiente, zonas válidas, validaciones, reglas SSH |
| Red | `cidrsubnet`, `cidrhost`, `cidrnetmask` | Subredes, validación de CIDR, máscara de red |
| Codificación y archivos | `templatefile`, `jsonencode` | `user_data`, secreto de la BD y manifiesto SSM |
| Validación | `can`, `regex`, `try` | Validaciones de variables, preconditions, accesos seguros |

Expresiones condicionales: NAT, Multi-AZ y protección de borrado por ambiente; recursos con `count` (RDS y objetos nuevos); bloques `dynamic` filtrados (SSH); `for` con `if` (zonas válidas).

---

## 6. Límites del Learner Lab considerados

- Solo `us-east-1` y `us-west-2`: validado en `var.region`.
- EC2 de nano a large y RDS de micro a medium: validado en `var.tipos_instancia`.
- **Máximo 9 EC2 por región** (con 20 o más la cuenta se desactiva): `cantidad_backends` acotado entre 1 y 4, y `02-desplegar.ps1` cancela el apply si se superaría el límite.
- No se pueden crear roles IAM: se usa el perfil existente `LabInstanceProfile`.
- Presupuesto de $50: NAT y Multi-AZ solo en prod. RDS no se detiene sola, así que hay que destruir los ambientes al terminar.

---

## 7. Validaciones y salvaguardas

1. `environment` ∈ {dev, qa, staging, prod}; `region` ∈ {us-east-1, us-west-2}.
2. Tipos EC2 y RDS permitidos por el lab; `cantidad_backends` entre 1 y 4; puertos y CIDR de las reglas válidos.
3. Precondition: el workspace activo debe coincidir con el ambiente (evita aplicar dev sobre el estado de prod).
4. Precondition: prod no admite instancias micro o nano.
5. Precondition: la región debe tener suficientes zonas que ofrezcan los tipos elegidos.
6. Postcondition: la AMI debe ser x86_64.
7. RDS en prod con `deletion_protection`. Como `prevent_destroy` no admite variables, se usa la protección nativa de AWS y se levanta de forma controlada con `forzar_desproteccion` en `05-destruir.ps1`.

La bitácora de depuración de la Evaluación Parcial 3 está en `BITACORA_DEPURACION.md`.
