# Usa uma imagem base oficial e leve do Python
FROM python:3.10-slim

# Define o diretório de trabalho dentro do ambiente virtual (contêiner)
WORKDIR /app

# Copia primeiro o arquivo de dependências para otimizar o processo de construção
COPY requirements.txt .

# Instala as dependências listadas no requirements.txt
RUN pip install --no-cache-dir -r requirements.txt

# Copia todo o resto do seu código (o app.py e a pasta templates) para dentro do ambiente
COPY . .

# Informa ao Fly.io que sua aplicação usará a porta 8080 para comunicação
EXPOSE 8080

# Comando final para iniciar o servidor web Gunicorn quando a aplicação for executada
CMD ["gunicorn", "--bind", "0.0.0.0:8080", "--workers", "1", "app:app"]