# Wait to be sure that SQL Server came up
sleep 90s

# Run the setup script to create the DB and the schema in the DB
# CAP-MOD: read the sa password from the environment instead of hardcoding it.
# NOTE: this script is not referenced by db/Dockerfile (which runs entrypoint.sh
# -> initdbs.sh) and it names a file, create-database.sql, that does not exist in
# this directory. It appears to be dead upstream code, left in place because
# deleting upstream files is prohibited by the Tier Policy.
/opt/mssql-tools/bin/sqlcmd -S localhost -U sa -P "$SA_PASSWORD" -d master -i create-database.sql
