## Backend
```shell
cd backend 
uv venv
source .venv/bin/activate
uv pip install -r requirements.txt
uvicorn app.main:app --reload --host 0.0.0.0 --port 8000
```

## Flutter App
```shell
cd greencare_app 
flutter pub get
flutter run --dart-define-from-file=env.json   
```

## Web App
```shell
cd web_app 
npm i
npm run dev
```