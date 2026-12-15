# Evaluación Parcial N° 3 - Infraestructura como Código I (AUY1103)
**Ponderación:** 30%  
**Institución:** Duoc UC - Escuela de Informática y Telecomunicaciones  
**Ambiente de Ejecución:** AWS Academy Learner Lab (`us-east-1`)  
**Integrantes:**
- Abraham Ravelo
- Albert Ruiz

---

## 1. Arquitectura de la Solución

El presente proyecto implementa una infraestructura altamente disponible, modular, parametrizada y declarativa sobre Amazon Web Services (AWS) utilizando **Terraform**. La solución consolida las competencias de persistencia de datos (EP1), modularización e iteración (EP2) y añade el uso avanzado de **funciones built-in** y **expresiones condicionales** (EP3) para gobernar tres ambientes aislados (`dev`, `qa`, `prod`) a partir de una única base de código.

```mermaid
flowchart TD
    subgraph Internet ["Zona de Internet Pública"]
        User["Cliente / Navegador Web"]
    end

    subgraph VPC ["VPC Corporativa (var.vpc_cidr)"]
        subgraph PublicSubnets ["Subredes Públicas (slice de Zonas con cidrsubnet)"]
            ALB_Web["ALB Sitio Web Estático\n(prefijo-web-alb)"]
            ALB_API["ALB Backends API\n(prefijo-api-alb)"]
            EC2_Web["EC2 Sitio Estático\n(Apache HTTP - templatefile)"]
            EC2_Backends["EC2 Backends Docker (1..N)\n(N = lookup(config, ambiente))"]
            NAT_GW["NAT Gateway\n(Condición: solo en prod)"]
        end

        subgraph DataSubnets ["Subredes de Datos (var.crear_subred_datos)"]
            RDS_DB["RDS MySQL 8.0\nMulti-AZ = es_prod\nDeletion Protection = es_prod\nBackups = lookup(config)"]
        end
    end

    User -->|"HTTP :80"| ALB_Web
    User -->|"HTTP :80"| ALB_API
    ALB_Web -->|"Target Group Web"| EC2_Web
    ALB_API -->|"Target Group API"| EC2_Backends
    EC2_Backends -->|"MySQL :3306"| RDS_DB
    EC2_Web -.->|"MySQL :3306"| RDS_DB

    RDS_DB -->|"destroy con conservar_datos"| Snapshot["Snapshot Final Persistente\n(final_snapshot_identifier)"]
    Snapshot -.->|"restauración (var.snapshot_restauracion)"| RDS_DB
```

### Componentes Principales:
1. **Red Dedicada (VPC):** Aprovisionada mediante el módulo del Terraform Registry `terraform-aws-modules/vpc/aws` (v5.8+). El CIDR base se define mediante `var.vpc_cidr`, derivando dinámicamente las subredes públicas y privadas de datos con `cidrsubnet()`.
2. **Balanceadores de Carga (ALBs):** Dos Application Load Balancers independientes:
   - **ALB Web:** Expone el portal estático corporativo, con control de acceso público y comprobación de salud en `/`.
   - **ALB API:** Expone el cluster de microservicios backend Docker, balanceando tráfico mediante algoritmo round-robin.
3. **Cómputo Modular (EC2):** Implementado con el módulo local reusable `./modules/servidor`, aprovisionando instancias con metadatos IMDSv2 obligatorios, scripts `user_data` renderizados con `templatefile()`, y distribución equitativa de subredes con `element()`.
4. **Base de Datos Persistente (RDS MySQL 8.0):** Instancia de base de datos relacional protegida en subredes privadas. La alta disponibilidad (Multi-AZ), la retención de backups y la protección contra borrado accidental son gobernadas automáticamente según el ambiente.

---

## 2. Convención de Nombres y Etiquetas Estandarizadas

Para garantizar idempotencia, orden y evitar valores fijos (*hardcoded*) en el código, se establecieron políticas de nomenclatura basadas en funciones built-in de cadenas:

- **Prefijo Corporativo:** Construido dinámicamente en `locals.tf` combinando las variables `empresa`, `proyecto` y `environment`:
  ```hcl
  prefijo_crudo = format("%s-%s-%s", var.empresa, var.proyecto, var.environment)
  prefijo       = lower(replace(trimspace(local.prefijo_crudo), " ", "-"))
  ```
- **Límite de 32 Caracteres en Balanceadores y Target Groups:** AWS ELBv2 impone un límite máximo estricto de 32 caracteres para los nombres de balanceadores y target groups. Se utiliza `substr()` para asegurar el cumplimiento sin truncamientos arbitrarios:
  ```hcl
  nombre_alb_web = substr(format("%s-web-alb", local.prefijo), 0, 32)
  nombre_alb_api = substr(format("%s-api-alb", local.prefijo), 0, 32)
  nombre_tg_web  = substr(format("%s-web-tg", local.prefijo), 0, 32)
  nombre_tg_api  = substr(format("%s-api-tg", local.prefijo), 0, 32)
  ```
- **Etiquetas Corporativas (`tags_comunes`):** Se centralizan con `merge()` y se inyectan a través del bloque `default_tags` del provider `aws`:
  ```hcl
  tags_comunes = merge(
    {
      Environment   = upper(var.environment)
      Owner         = title(join(" - ", var.integrantes))
      Project       = var.proyecto
      Empresa       = var.empresa
      Asignatura    = "AUY1103"
      GestionadoPor = "Terraform"
      Workspace     = terraform.workspace
    },
    var.tags_extra
  )
  ```
  *(Nota técnica: AWS ELBv2 y RDS rechazan comas en los valores de etiquetas mediante validación regex `^([\p{L}\p{Z}\p{N}_.:/=+\-@]*)$`, por lo que se utilizó el guión ` - ` como separador en `join()`)*.

---

## 3. Tabla de Funciones Built-in Utilizadas

La rúbrica exige la utilización de un mínimo de 5 funciones de cadenas, 5 de colecciones, 2 de red, 1 de codificación/archivos y 1 de validación. La siguiente tabla documenta la totalidad de las funciones implementadas:

| Categoría | Función Built-in | Archivo | Línea / Contexto | Propósito Técnico |
| :--- | :--- | :--- | :--- | :--- |
| **Cadenas** | `lower()` | `locals.tf` | L11 | Normaliza el prefijo del proyecto a minúsculas |
| **Cadenas** | `format()` | `locals.tf` | L10, L14-17 | Compone nombres estandarizados (`empresa-proyecto-ambiente`) |
| **Cadenas** | `replace()` | `locals.tf` | L11 | Reemplaza espacios accidentales por guiones medios |
| **Cadenas** | `trimspace()` | `locals.tf` | L11 | Elimina espacios iniciales y finales de cadenas de entrada |
| **Cadenas** | `substr()` | `locals.tf` | L14-17 | Recorta nombres de ALBs y Target Groups a $\le 32$ caracteres |
| **Cadenas** | `upper()` | `locals.tf` | L22 | Formatea el ambiente en mayúsculas (`DEV`, `QA`, `PROD`) |
| **Cadenas** | `title()` | `locals.tf` | L23 | Capitaliza los nombres propios de los integrantes en la etiqueta Owner |
| **Cadenas** | `join()` | `locals.tf` | L23 | Concatena la lista de integrantes en un único string delimitado |
| **Colecciones** | `merge()` | `locals.tf` | L20 | Combina mapa de etiquetas estándar con etiquetas adicionales |
| **Colecciones** | `lookup()` | `locals.tf` | L57-59 | Extrae valores de la matriz `config` según ambiente con fallback |
| **Colecciones** | `contains()` | `variables.tf`, `locals.tf` | Var L11, Locals L65 | Valida valores permitidos y filtra reglas de seguridad por ambiente |
| **Colecciones** | `slice()` | `locals.tf` | L71 | Selecciona exactamente la cantidad de AZs solicitada (`var.cantidad_zonas`) |
| **Colecciones** | `sort()` | `locals.tf` | L71 | Ordena alfabéticamente las zonas de disponibilidad para estabilidad |
| **Colecciones** | `element()` | `modules/servidor/main.tf` | L6 | Distribuye cíclicamente instancias entre las subredes disponibles |
| **Colecciones** | `toset()` | `network.tf` | L54, L80 | Convierte lista de puertos en set para iteración en bloques dynamic |
| **Colecciones** | `length()` | `outputs.tf` | L41 | Verifica cardinalidad de IPs públicas generadas por el NAT Gateway |
| **Colecciones** | `try()` | `outputs.tf` | L46, L51 | Acceso seguro a atributos de recursos condicionales sin fallas de índice |
| **Red** | `cidrsubnet()` | `locals.tf` | L76, L82 | Subdivide el CIDR de la VPC para subredes públicas y de base de datos |
| **Red** | `cidrhost()` | `variables.tf` | L49 | Valida que la entrada `var.vpc_cidr` sea una red IPv4 válida |
| **Red** | `cidrnetmask()`| `outputs.tf` | L35 | Deriva y publica la máscara de red de la VPC en notación decimal |
| **Archivos** | `templatefile()`| `compute.tf` | L16, L37 | Renderiza scripts `user_data` inyectando variables dinámicas |
| **Tipos y Validación** | `can()` | `variables.tf` | L20, L31, L49 | Verifica si una expresión se evalúa sin arrojar error |
| **Tipos y Validación** | `regex()` | `variables.tf` | L20, L31, L82 | Valida patrones sintácticos de identificadores y familias EC2 |

---

## 4. Matriz de Parametrización y Condiciones por Ambiente

La totalidad de las diferencias de infraestructura entre `dev`, `qa` y `prod` se gobiernan de forma declarativa mediante el mapa `local.config`, operadores ternarios y expresiones condicionales:

| Parámetro / Recurso | DEV | QA | PROD | Técnica Terraform Utilizada |
| :--- | :---: | :---: | :---: | :--- |
| **Instancias Backend Docker** | 2 | 3 | 4 | `lookup(local.config[var.environment], "backends_count", 2)` |
| **Tipo de Instancia EC2** | `t3.micro` | `t3.micro` | `t3.small` | `lookup(local.config[var.environment], "tipo_instancia", "t3.micro")` |
| **Zonas de Disponibilidad (AZs)**| 2 | 2 | 3 | `slice(sort(azs), 0, var.cantidad_zonas)` |
| **Subredes Públicas** | 2 (`/20`) | 2 (`/20`) | 3 (`/20`) | `[for i in range(var.cantidad_zonas) : cidrsubnet(...)]` |
| **Subredes de Base de Datos** | 2 (`/20`) | 2 (`/20`) | 3 (`/20`) | Expresión condicional `var.crear_subred_datos ? [...] : []` |
| **NAT Gateway** | No (0) | No (0) | Sí (1) | Condición `enable_nat_gateway = local.es_prod` en VPC |
| **RDS Multi-AZ** | No (`false`) | No (`false`) | Sí (`true`) | Operador ternario `local.es_prod ? true : false` |
| **Retención Backups RDS** | 1 día | 3 días | 7 días | `lookup(local.config[var.environment], "backup_retention_days", 1)` |
| **Snapshot Final RDS** | Según `conservar_datos` | Sí (`skip=false`) | Sí (`skip=false`)| Condición compuesta `!(es_prod \|\| qa \|\| conservar_datos)` |
| **Deletion Protection RDS** | `false` | `false` | `true` | Operador ternario `local.es_prod ? true : false` |
| **Regla Administración (SSH :22)**| Habilitada | Deshabilitada | Deshabilitada | Bloque `dynamic` con filtro `for ... if contains(ambientes, env)` |
| **Etiqueta Environment** | `DEV` | `QA` | `PROD` | Función `upper(var.environment)` |
| **Prefijo de Recursos** | `duoc-plataforma-dev` | `duoc-plataforma-qa` | `duoc-plataforma-prod` | `lower(replace(format(...)))` |
| **Recursos Totales Planificados** | **38 recursos** | **40 recursos** | **56 recursos** | Comparativa de `terraform plan` entre ambientes |

---

## 5. Documentación del Módulo Local `./modules/servidor`

El módulo local encapsula el aprovisionamiento homogéneo y seguro de instancias EC2, reutilizándose tanto para la capa Web como para los microservicios Backend:

### Entradas (`variables.tf`):
- `nombre` *(string, obligatorio)*: Prefijo identificador de las instancias.
- `cantidad` *(number, default: 1)*: Número de réplicas a instanciar con `count`.
- `tipo_instancia` *(string, default: "t3.micro")*: Tipo de tamaño computacional EC2.
- `ami_id` *(string, obligatorio)*: Identificador de la AMI oficial x86_64.
- `subnet_ids` *(list(string), obligatorio)*: Lista de subredes donde se balanceará la asignación.
- `security_group_ids` *(list(string), obligatorio)*: Grupos de seguridad asignados a las ENIs.
- `user_data` *(string, default: null)*: Script de inicialización de la máquina.
- `instance_profile` *(string, default: null)*: Rol IAM asociado (`LabInstanceProfile`).
- `tags` *(map(string), default: {})*: Metadatos de etiquetado adicionales.

### Salidas (`outputs.tf`):
- `ids`: Lista de IDs de instancias aprovisionadas (`aws_instance.this[*].id`).
- `private_ips`: Lista de direcciones IP privadas.
- `public_ips`: Lista de direcciones IP públicas asignadas.

---

## 6. Validaciones, Salvaguardas y Justificación de `prevent_destroy`

### Bloques de Validación y Guardas:
1. **Validación de Ambiente:** `var.environment` restringido con `contains(["dev", "qa", "prod"], var.environment)`.
2. **Validación de CIDR:** `var.vpc_cidr` verificado con `can(cidrhost(var.vpc_cidr, 0))`.
3. **Validación de Zonas:** `var.cantidad_zonas` acotado a rango $[2, 3]$.
4. **Validación de Nombres:** `var.empresa` y `var.proyecto` validados con expresiones regulares `can(regex("^[a-z][a-z0-9-]{2,15}$", ...))`.
5. **Precondition de Workspace:** Garantiza que no se aplique la configuración de un ambiente sobre el estado de otro (`terraform.workspace == var.environment`).
6. **Precondition de Producción:** Bloquea el uso de tipos de cómputo `micro` o `nano` en ambientes productivos.
7. **Postcondition de AMI:** En `data "aws_ami" "al2023"`, asegura que la imagen resuelta pertenezca a la arquitectura de 64 bits (`self.architecture == "x86_64"`).

### Justificación Técnica sobre `lifecycle { prevent_destroy }`:
El bloque meta-argumental `lifecycle { prevent_destroy = true }` está diseñado para prevenir destrucciones accidentales a nivel del motor de Terraform. Sin embargo, **Terraform no permite el uso de variables ni expresiones dinámicas dentro del bloque `lifecycle`**. Esto se debe a que el grafo de dependencias de Terraform procesa las directivas de ciclo de vida en la fase estática de análisis léxico y sintáctico, mucho antes de que las variables, locals o funciones sean interpoladas.

Si se definiera `prevent_destroy = local.es_prod`, Terraform fallaría con un error fatal de configuración.  
**Solución implementada:** Se sustituyó la protección estática de Terraform por la salvaguarda nativa provista por la API de AWS en el recurso RDS mediante el argumento dinámico:
```hcl
deletion_protection = local.rds_deletion_protection # local.es_prod ? true : false
```
De esta manera, en el ambiente productivo (`prod`) cualquier solicitud de destrucción es interceptada y rechazada a nivel de la API de AWS RDS, garantizando la persistencia sin comprometer la flexibilidad del código en `dev` y `qa`.

---

## 7. Análisis de Impacto por Cambios en la VPC

Al realizar modificaciones sobre los parámetros de red en un ambiente existente, el motor de Terraform evalúa qué cambios pueden aplicarse en caliente (*in-place*, `~`) y cuáles requieren reemplazo destructivo (*destroy and recreate*, `-/+`):

1. **Incremento de Zonas (`var.cantidad_zonas: 2 -> 3`):**
   - **En sitio (`~`):** La VPC se actualiza sin destruirse. Las tablas de ruteo existentes mantienen su configuración.
   - **Creación (`+`):** Se crean la tercera subred pública y la tercera subred de base de datos (`10.0.32.0/20` y `10.0.160.0/20`), sus asociaciones de tabla de ruteo y se añade la subred al grupo `aws_db_subnet_group`. Los balanceadores ALB se actualizan en sitio para incorporar la nueva zona sin corte de servicio.
2. **Cambio del CIDR de la VPC (`var.vpc_cidr: 10.0.0.0/16 -> 10.1.0.0/16`):**
   - **Recreación destructiva (`-/+`):** AWS no permite modificar el bloque CIDR primario de una VPC existente. Por consiguiente, Terraform marca el recurso `aws_vpc` con `forces replacement`.
   - **Efecto en cascada:** Al recrearse la VPC raíz, se fuerza la destrucción y recreación de **todas** las subredes, tablas de ruteo, grupos de seguridad, interfaces de red (ENIs), balanceadores ALB, instancias EC2 y la base de datos RDS. Para mitigar pérdida de datos en este escenario, la regla de persistencia con snapshot final asegura la posibilidad de restauración en la nueva VPC.

---

## 8. Ciclo de Persistencia de Base de Datos Demostrado

El ciclo de persistencia para RDS MySQL cumple el flujo formal:
1. **Despliegue y Carga Inicial:** Se insertaron registros en la tabla corporativa `alumnos`.
2. **Destrucción con Retención:** Al ejecutar `terraform destroy` con `conservar_datos = true`, Terraform no destruyó la base a ciegas: invocó a la API de AWS RDS generando el snapshot final identificado por:
   ```hcl
   final_snapshot_identifier = "${local.prefijo}-final-${random_id.snapshot.hex}"
   ```
3. **Restauración Declarativa:** Se alimentó la variable `var.snapshot_restauracion` con dicho identificador en `dev.tfvars` y se ejecutó `terraform apply`.
4. **Verificación:** La nueva instancia RDS se aprovisionó clonando el volumen del snapshot, preservando de manera íntegra las tablas y registros preexistentes.
