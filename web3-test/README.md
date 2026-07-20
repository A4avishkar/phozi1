# Vercel Test Project

This is a test project to verify Vercel deployment is working correctly.

## Test Endpoints

1. **GET /api/hello** - Simple hello world response
2. **GET /api/test** - Detailed test response with headers
3. **POST /api/test** - Test POST request handling

## How to Test

After deployment, test these URLs:

- `https://your-vercel-url.vercel.app/api/hello`
- `https://your-vercel-url.vercel.app/api/test`

## Expected Responses

### GET /api/hello
```json
{
  "message": "Hello from Vercel!",
  "timestamp": "2024-01-01T12:00:00.000Z"
}
```

### GET /api/test
```json
{
  "message": "Vercel test API is working!",
  "timestamp": "2024-01-01T12:00:00.000Z",
  "method": "GET",
  "headers": {...}
}
```

### POST /api/test
```json
{
  "message": "POST request received successfully!",
  "timestamp": "2024-01-01T12:00:00.000Z",
  "method": "POST",
  "body": {...},
  "headers": {...}
}
``` 