export default function handler(req, res) {
  // Enable CORS
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type');

  if (req.method === 'OPTIONS') {
    return res.status(200).end();
  }

  const envVars = {
    CLIENT_ID: process.env.CLIENT_ID ? 'SET' : 'NOT SET',
    CLIENT_SECRET: process.env.CLIENT_SECRET ? 'SET' : 'NOT SET',
    CLIENT_ID_PREFIX: process.env.CLIENT_ID ? process.env.CLIENT_ID.substring(0, 15) : 'MISSING',
    CLIENT_ID_LENGTH: process.env.CLIENT_ID ? process.env.CLIENT_ID.length : 0,
    CLIENT_SECRET_LENGTH: process.env.CLIENT_SECRET ? process.env.CLIENT_SECRET.length : 0,
    ALL_ENV_KEYS: Object.keys(process.env).filter(key => key.includes('CLIENT')),
    timestamp: new Date().toISOString()
  };

  res.status(200).json(envVars);
} 