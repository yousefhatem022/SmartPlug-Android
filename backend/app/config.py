from pydantic_settings import BaseSettings, SettingsConfigDict

class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file='.env', extra='ignore')
    app_name: str = 'SmartPlug API'
    database_url: str = 'sqlite:///./smartplug.db'
    mqtt_host: str = 'localhost'
    mqtt_port: int = 8883
    mqtt_username: str = ''
    mqtt_password: str = ''
    mqtt_tls: bool = True
    mqtt_ca_file: str = ''
    device_id: str = 'smartplug-01'
    device_token: str = 'CHANGE_ME_DEVICE_TOKEN'
    admin_username: str = 'admin'
    admin_password: str = 'CHANGE_ME_ADMIN_PASSWORD'
    jwt_secret: str = 'CHANGE_ME_RANDOM_64_CHAR_SECRET'
    cors_origins: str = 'http://localhost:5173'

settings = Settings()
