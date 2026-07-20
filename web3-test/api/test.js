export default async function handler(req, res) {
  // Enable CORS for testing
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type');

  if (req.method === 'OPTIONS') {
    return res.status(200).end();
  }

  if (req.method === 'GET') {
    return res.status(200).json({
      message: 'Vercel test API is working!',
      timestamp: new Date().toISOString(),
      method: req.method,
      headers: req.headers,
    });
  }

  if (req.method === 'POST') {
    return res.status(200).json({
      message: 'POST request received successfully!',
      timestamp: new Date().toISOString(),
      method: req.method,
      body: req.body,
      headers: req.headers,
    });
  }

  return res.status(405).json({ error: 'Method not allowed' });
} 