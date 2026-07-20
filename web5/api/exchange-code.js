import axios from 'axios';

export default async function handler(req, res) {
  // Enable CORS for all origins
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type');

  // Handle preflight OPTIONS request
  if (req.method === 'OPTIONS') {
    return res.status(200).end();
  }

  if (req.method !== 'POST') {
    return res.status(405).json({ error: 'Method not allowed' });
  }

  // Log the raw body and headers
  console.log('Headers:', req.headers);
  console.log('Raw body:', req.body);

  let body = req.body;
  if (!body || typeof body === 'string') {
    try {
      body = JSON.parse(body || '{}');
    } catch (e) {
      console.log('JSON parse error:', e);
      return res.status(400).json({ error: 'Invalid JSON body' });
    }
  }

  const { code, code_verifier, redirect_uri } = body;

  if (!code || !code_verifier || !redirect_uri) {
    console.log('Missing parameters:', body);
    return res.status(400).json({ error: 'Missing parameters' });
  }

  const client_id = process.env.CLIENT_ID;
  const client_secret = process.env.CLIENT_SECRET;

  try {
    const params = new URLSearchParams();
    params.append('client_id', client_id);
    params.append('client_secret', client_secret);
    params.append('code', code);
    params.append('code_verifier', code_verifier);
    params.append('redirect_uri', redirect_uri);
    params.append('grant_type', 'authorization_code');

    console.log('Sending token exchange request to Google with redirect_uri:', redirect_uri);
    console.log('Using client_id:', client_id);

    const response = await axios.post(
      'https://oauth2.googleapis.com/token',
      params,
      { headers: { 'Content-Type': 'application/x-www-form-urlencoded' } }
    );

    return res.status(200).json(response.data);
  } catch (error) {
    const errorBody = error.response?.data || error.message;
    console.log('Google exchange error:', errorBody);
    return res.status(500).json({
      error: errorBody,
      debug: {
        sent_redirect_uri: redirect_uri,
        client_id_prefix: client_id ? client_id.substring(0, 10) : 'MISSING'
      }
    });
  }
}