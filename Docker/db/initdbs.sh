# CAP-MOD: read the sa password from the SA_PASSWORD environment variable the
# container already receives instead of hardcoding it. The literal password that
# was here is published upstream, and hardcoding it here would silently break
# database creation the moment the operator set a real password in Docker/.env.
sleep 90s
/opt/mssql-tools/bin/sqlcmd -S localhost -U sa -P "$SA_PASSWORD" -d master -i create-databases.sql