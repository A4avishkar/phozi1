export default function handler(req, res) {
  // Simple CORS headers
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'GET, POST');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type');

  if (req.method === 'GET') {
    return res.status(200).json({ message: 'GET works!' });
  }

  if (req.method === 'POST') {
    return res.status(200).json({ 
      message: 'POST works!',
      receivedBody: req.body || 'No body received'
    });
  }

  return res.status(405).json({ error: 'Method not allowed' });
} 