# App Financiera (HelpFinance)

Plataforma de gestión financiera personal estructurada como un **Monorepo** que integra una aplicación cliente multiplataforma/web y una API RESTful bajo principios de arquitectura limpia.

---

## 🏗️ Arquitectura del Proyecto

El repositorio está organizado en dos módulos principales:

```text
app-financiera/
├── backend/     # API REST en Python con FastAPI, SQLAlchemy 2.0, Alembic y PostgreSQL
└── frontend/    # Aplicación cliente en Flutter (enfocada en Flutter Web)
```

- **[Backend](./backend)**: Desarrollado con **FastAPI** y **PostgreSQL**. Implementa arquitectura limpia separando reglas de negocio (`dominio`), lógica de aplicación (`casos_de_uso`) e infraestructura/rutas HTTP (`adaptadores`). Incluye autenticación JWT, migraciones con **Alembic** y validación de seguridad.
- **[Frontend](./frontend)**: Desarrollado con **Flutter Web**. Consume la API del backend para gestionar cuentas, distribución de ingresos, movimientos, metas de ahorro, inversiones, conexión bancaria y panel de actividad.

---

## 📋 Requisitos Previos

Asegúrate de tener instaladas las siguientes herramientas antes de comenzar:

1. **Git**: Para clonar el repositorio y gestionar versiones.
2. **Python 3.10+** (recomendado 3.12+): Junto con `pip` y el módulo `venv`.
3. **PostgreSQL** (v14 o superior): Servidor de base de datos relacional activo en local.
4. **Flutter SDK** (con soporte Web habilitado): Verifica tu instalación con `flutter doctor`.
5. **Navegador basado en Chromium** (Google Chrome, Microsoft Edge o Brave): Para ejecutar y depurar el cliente web.

---

## ⚙️ Configuración y Ejecución del Backend

### 1. Clonar el repositorio e ingresar al directorio del backend

```bash
git clone <URL_DEL_REPOSITORIO>
cd app-financiera/backend
```

### 2. Crear y activar el entorno virtual (`venv`)

**En Windows (PowerShell):**

```powershell
python -m venv venv
.\venv\Scripts\Activate.ps1
```

> **Nota:** Si PowerShell bloquea la ejecución de scripts, ejecuta previamente:
> `Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope CurrentUser`

**En Linux, macOS o Git Bash (Windows):**

```bash
python3 -m venv venv
source venv/bin/activate
```

### 3. Instalar las dependencias

Con el entorno virtual activado, instala los paquetes requeridos:

```bash
pip install -r requirements.txt
```

*(Opcional para entorno de desarrollo y pruebas: `pip install -r requirements-dev.txt`)*

### 4. Crear la base de datos en PostgreSQL

Conéctate a tu instancia local de PostgreSQL (usando `psql`, pgAdmin o DBeaver) y crea la base de datos del proyecto:

```sql
CREATE DATABASE app_financiera;
```

### 5. Configurar las variables de entorno (`.env`)

Copia el archivo de plantilla [`.env.example`](./backend/.env.example) para crear tu archivo `.env` local:

**En Windows (PowerShell):**

```powershell
Copy-Item .env.example .env
```

**En Linux / macOS / Git Bash:**

```bash
cp .env.example .env
```

Edita el archivo `backend/.env` con tus credenciales locales de PostgreSQL y parámetros de seguridad:

```env
ENTORNO=desarrollo
DATABASE_URL=postgresql+psycopg://usuario:tu_password_aqui@localhost:5432/app_financiera
SECRET_KEY=clave_secreta_de_ejemplo_cambia_esto_en_produccion
ALGORITHM=HS256
ACCESS_TOKEN_EXPIRE_MINUTES=30
CORS_ORIGINS=http://localhost:5000,http://localhost:8080
CORREO_MODO=consola
PROXIES_CONFIABLES=0
```

### 6. Ejecutar las migraciones de la base de datos

Aplica el esquema de tablas actualizado utilizando **Alembic**:

```bash
alembic upgrade head
```

### 7. Iniciar el servidor de desarrollo

Levanta la API con **Uvicorn** en modo de recarga automática:

```bash
uvicorn app.main:app --reload
```

- **API Base URL:** `http://127.0.0.1:8000`
- **Documentación interactiva (Swagger UI):** `http://127.0.0.1:8000/docs`
- **Health Check:** `http://127.0.0.1:8000/salud`

---

## 💻 Configuración y Ejecución del Frontend

Abre una **nueva terminal** en la raíz del proyecto y navega hacia la carpeta `frontend`:

```bash
cd app-financiera/frontend
```

### 1. Descargar las dependencias de Flutter

```bash
flutter pub get
```

### 2. Verificar la URL base del Backend

Revisa el archivo [`frontend/lib/nucleo/config.dart`](./frontend/lib/nucleo/config.dart) para confirmar que la URL por defecto apunte al servidor local del backend (`http://127.0.0.1:8000`):

```dart
class Config {
  static const String urlApi = String.fromEnvironment(
    'API_URL',
    defaultValue: 'http://127.0.0.1:8000',
  );
}
```

> Si necesitas apuntar a otra dirección o puerto sin modificar el código fuente, puedes pasar `--dart-define=API_URL=http://localhost:8000` al ejecutar Flutter.

### 3. Ejecutar la aplicación en modo servidor web

Inicia el cliente web en el puerto `8080`:

```bash
flutter run -d web-server --web-port 8080
```

Una vez compilado, abre tu navegador Chromium e ingresa a:

- **URL del Frontend:** `http://localhost:8080`

---

## 🔒 Seguridad y Buenas Prácticas del Repositorio

Para proteger la integridad del proyecto y las credenciales de desarrollo/producción, es fundamental cumplir con las siguientes normas de seguridad:

### Archivos excluidos del control de versiones (`.gitignore`)

Los siguientes archivos y directorios deben permanecer estrictamente privados en cada entorno local y **nunca** deben subirse al repositorio:

- **Variables de entorno y secretos (`.env`, `*.env`):** Contienen cadenas de conexión con credenciales de base de datos (`DATABASE_URL`), claves criptográficas (`SECRET_KEY`) y configuraciones sensibles del servidor. Solo el archivo de plantilla [`.env.example`](./backend/.env.example) con valores ficticios debe versionarse.
- **Respaldos y volcados de base de datos (`*.sql`, `*.dump`):** Pueden contener datos personales o financieros de prueba/producción y estructura sensible.
- **Entornos virtuales y caché de Python (`venv/`, `__pycache__/`):** Son propios de cada sistema operativo y máquina local.
- **Artefactos de compilación y herramientas de Flutter (`build/`, `.dart_tool/`):** Archivos autogenerados durante la compilación y ejecución del cliente web.

### Manejo de credenciales y `SECRET_KEY`

- **Prohibición de credenciales en código:** Nunca subas contraseñas reales, tokens de acceso, claves de API ni certificados al historial de Git.
- **Generación de `SECRET_KEY` local:** Cada desarrollador o entorno de despliegue debe generar su propia clave secreta `SECRET_KEY` única para la firma de tokens JWT (no utilices el valor por defecto de `.env.example` fuera de pruebas básicas). Puedes generar una clave segura ejecutando en tu terminal:
  ```bash
  python -c "import secrets; print(secrets.token_urlsafe(32))"
  ```

---

## 🧪 Comandos Útiles de Verificación

- **Ejecutar pruebas del backend:**
  ```bash
  cd backend
  pytest
  ```
- **Analizar código del frontend:**
  ```bash
  cd frontend
  flutter analyze
  ```
