# Bitácora de Depuración y Resolución de Incidencias
**Asignatura:** Infraestructura como Código I (AUY1103) - Evaluación Parcial N° 3  
**Integrantes:** Abraham Ravelo - Albert Ruiz  
**Institución:** Duoc UC  

---

## Resumen Ejecutivo

Durante el ciclo de desarrollo, parametrización y despliegue multi-ambiente de la infraestructura con Terraform, se identificaron, diagnosticaron y solucionaron incidencias técnicas vinculadas al uso de funciones built-in, salvaguardas de ciclo de vida, compatibilidad con APIs de AWS y validación de precondiciones. El presente documento detalla la trazabilidad completa de cada una de ellas, registrando el error original, la herramienta de diagnóstico utilizada, la causa raíz analizada, la corrección implementada y la evidencia de resolución.

---

## Incidencia N° 1: Error en función built-in `coalescelist` en módulo de Registro VPC

- **Herramienta de Diagnóstico:** `terraform plan -var-file=env/dev.tfvars`
- **Etapa Asociada:** Etapa 1 / Etapa 3 (Integración de módulo del registro y subredes derivadas).
- **Mensaje de Error Original:**
  ```text
  Error: Error in function call
    on .terraform\modules\vpc\main.tf line 452, in resource "aws_route_table_association" "database":
   452:     coalescelist(aws_route_table.database[*].id, aws_route_table.private[*].id),
      ├────────────────
      │ while calling coalescelist(vals...)
      │ aws_route_table.database is empty tuple
      │ aws_route_table.private is empty tuple
  Call to function "coalescelist" failed: no non-null arguments.
  ```
- **Causa Raíz:**
  Al configurar las subredes de base de datos (`database_subnets = local.subredes_datos`), el módulo oficial de VPC (`terraform-aws-modules/vpc/aws`) intenta asociar las subredes creadas mediante la función built-in `coalescelist()`, buscando el ID de una tabla de ruteo de datos o, en su defecto, privada. Dado que no se definieron subredes privadas estándar en desarrollo ni se activó la directiva para crear una tabla de ruteo específica de base de datos, ambas listas retornaron tuplas vacías (`[]`), provocando el fallo de `coalescelist` al no recibir ningún argumento no nulo.
- **Corrección Aplicada:**
  Se agregó la directiva de configuración explícita en `network.tf` para aprovisionar la tabla de ruteo dedicada a las subredes de datos:
  ```hcl
  create_database_subnet_route_table = var.crear_subred_datos
  ```
- **Evidencia de Resolución:**
  Tras la corrección, `terraform plan` evaluó `coalescelist` exitosamente recibiendo el identificador de la nueva tabla de ruteo (`aws_route_table.database[0].id`), generando un plan limpio de 38 recursos a agregar.

---

## Incidencia N° 2: Error en función built-in `element()` con lista vacía en ruta NAT Gateway de Producción

- **Herramienta de Diagnóstico:** `terraform plan -var-file=env/prod.tfvars`
- **Etapa Asociada:** Etapa 3 (Parametrización condicional por ambiente - NAT Gateway condicional en prod).
- **Mensaje de Error Original:**
  ```text
  Error: Error in function call
    on .terraform\modules\vpc\main.tf line 1140, in resource "aws_route" "private_nat_gateway":
  1140:   route_table_id = element(aws_route_table.private[*].id, count.index)
      ├────────────────
      │ while calling element(list, index)
      │ aws_route_table.private is empty tuple
      │ count.index is 0
  Call to function "element" failed: cannot use element function with an empty list.
  ```
- **Causa Raíz:**
  En el ambiente de producción (`prod`), la condición `enable_nat_gateway = local.es_prod` habilitó el NAT Gateway. El módulo VPC vincula por diseño la salida del NAT Gateway con las tablas de ruteo privadas de la VPC. Como el código inicial no suministraba `private_subnets`, la tupla `aws_route_table.private[*].id` resultó vacía (`[]`). La función built-in `element(list, index)` no admite listas vacías y arrojó un error fatal durante la fase de planificación del grafo.
- **Corrección Aplicada:**
  Se parametrizó condicionalmente la creación de subredes privadas para el ambiente productivo en `network.tf`:
  ```hcl
  private_subnets = local.es_prod ? [for i in range(var.cantidad_zonas) : cidrsubnet(var.vpc_cidr, 4, i + 4)] : []
  ```
  De este modo, en producción se generan 3 subredes privadas dedicadas (`10.20.64.0/20`, etc.) con su correspondiente tabla de ruteo privada, satisfaciendo el requerimiento de la función `element()`.
- **Evidencia de Resolución:**
  Ejecución exitosa de `terraform plan` en el workspace `prod`, generando el archivo `prod.plan` con 56 recursos (incluyendo el NAT Gateway, Elastic IP, subredes privadas y tablas de ruteo).

---

## Incidencia N° 3: Fallo en API de AWS ELBv2 y RDS por caracteres restringidos al usar `join(", ", ...)`

- **Herramienta de Diagnóstico:** `terraform apply` / AWS API Error Response
- **Etapa Asociada:** Etapa 2 (Convención de nombres y etiquetas corporativas comunes).
- **Mensaje de Error Original:**
  ```text
  Error: creating ELBv2 application Load Balancer (duoc-plataforma-dev-web-alb): operation error Elastic Load Balancing v2:
  CreateLoadBalancer, https response error StatusCode: 400, RequestID: 9cb105f5-405d-4cf8-aeaf-d2f9ba6e71b1,
  api error ValidationError: 1 validation error detected: Value 'Abraham Ravelo, Albert Ruiz' at 'tags.8.member.value'
  failed to satisfy constraint: Member must satisfy regular expression pattern: ^([\p{L}\p{Z}\p{N}_.:/=+\-@]*)$
  ```
- **Causa Raíz:**
  Para la etiqueta `Owner`, se implementó inicialmente la expresión `title(join(", ", var.integrantes))`. Si bien la sintaxis de Terraform es válida, la API de AWS para balanceadores (ELBv2) y bases de datos (RDS) valida el valor de las etiquetas contra una expresión regular que restringe los caracteres especiales, prohibiendo terminantemente la coma (`,`).
- **Corrección Aplicada:**
  Se modificó la llamada a la función built-in `join()` en `locals.tf`, reemplazando el delimitador de coma y espacio por guión medio:
  ```hcl
  Owner = title(join(" - ", var.integrantes))
  ```
- **Evidencia de Resolución:**
  Despliegue inmediato y sin errores de `aws_lb.web`, `aws_lb.api`, target groups y el grupo de subredes RDS.

---

## Incidencia N° 4: Bloqueo de Despliegue por Precondition de Workspace y Entorno

- **Herramienta de Diagnóstico:** `terraform plan -var-file=env/prod.tfvars` (ejecutado deliberadamente en workspace `dev`)
- **Etapa Asociada:** Etapa 4 (Validaciones y salvaguardas).
- **Mensaje de Error Obtenido:**
  ```text
  Error: Resource precondition failed
    on network.tf line 11, in resource "terraform_data" "guardas_validacion":
    11:       condition     = terraform.workspace == var.environment
      ├────────────────
      │ terraform.workspace is "dev"
      │ var.environment is "prod"

  Workspace activo 'dev' no coincide con el ambiente configurado 'prod'.
  Ejecute: terraform workspace select prod
  ```
- **Causa Raíz:**
  Mecanismo de seguridad de Terraform implementado a través de un bloque `precondition` dentro de un recurso `terraform_data`. Evita que un operador aplique accidentalmente los parámetros de un entorno crítico sobre el archivo de estado de otro entorno.
- **Corrección / Acción Requerida:**
  Cambiar al workspace correspondiente antes de planificar o aplicar:
  ```bash
  terraform workspace select prod
  ```
- **Evidencia de Resolución:**
  Al seleccionar el workspace `prod`, la precondición se evaluó como verdadera y permitió la planificación normal.

---

## Incidencia N° 5: Invocación de función `lookup()` sin valor por defecto sobre clave inexistente

- **Herramienta de Diagnóstico:** `terraform console`
- **Etapa Asociada:** Etapa 3 / Etapa 5 (Evaluación interactiva de funciones y mapa de configuración).
- **Mensaje de Error Original:**
  ```text
  > lookup({ a = 1 }, "b")
  │ Error: Invalid function argument
  │ Invalid value for "inputMap" parameter: the given object has no attribute "b".
  ```
- **Causa Raíz:**
  La función built-in `lookup(map, key, [default])` requiere obligatoriamente un tercer argumento cuando la clave consultada no se encuentra presente en el mapa. Si se omite, Terraform detiene la evaluación con un error de argumento inválido.
- **Corrección Aplicada:**
  Asegurar en todo el código base que las llamadas a `lookup()` incluyan un valor por defecto explícito y seguro:
  ```hcl
  tipo_instancia = lookup(local.config[var.environment], "tipo_instancia", "t3.micro")
  ```
- **Evidencia de Resolución:**
  En `terraform console`:
  ```text
  > lookup({ a = 1 }, "b", "default_val")
  "default_val"
  ```
