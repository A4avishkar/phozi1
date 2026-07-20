export default async function handler(req, res) {
  // Enable CORS for all origins
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type');

  // Handle preflight OPTIONS request
  if (req.method === 'OPTIONS') {
    return res.status(200).end();
  }

  if (req.method !== 'GET') {
    return res.status(405).json({ error: 'Method not allowed' });
  }

  console.log('Environment check requested');
  console.log('CLIENT_ID exists:', !!process.env.CLIENT_ID);
  console.log('CLIENT_SECRET exists:', !!process.env.CLIENT_SECRET);

  return res.status(200).json({
    message: 'Environment variables logged to console',
    hasClientId: !!process.env.CLIENT_ID,
    hasClientSecret: !!process.env.CLIENT_SECRET,
    timestamp: new Date().toISOString()
  });
}
