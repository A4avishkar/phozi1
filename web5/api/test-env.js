export default function handler(req, res) {
  res.status(200).json({
    message: 'Environment variables test',
    hasClientId: !!process.env.CLIENT_ID,
    hasClientSecret: !!process.env.CLIENT_SECRET,
    clientIdLength: process.env.CLIENT_ID ? process.env.CLIENT_ID.length : 0,
    clientSecretLength: process.env.CLIENT_SECRET ? process.env.CLIENT_SECRET.length : 0,
    timestamp: new Date().toISOString()
  });
} 