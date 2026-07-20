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

  try {
    console.log('Starting OAuth2 test...');
    console.log('Environment variables available:', {
      hasClientId: !!process.env.CLIENT_ID,
      hasClientSecret: !!process.env.CLIENT_SECRET
    });

    const { code, code_verifier, redirect_uri } = req.body;
    console.log('Received parameters:', { code, code_verifier, redirect_uri });

    if (!code || !code_verifier || !redirect_uri) {
      return res.status(400).json({ error: 'Missing parameters' });
    }

    const client_id = process.env.CLIENT_ID;
    const client_secret = process.env.CLIENT_SECRET;

    console.log('About to make Google OAuth2 request...');

    const params = new URLSearchParams();
    params.append('client_id', client_id);
    params.append('client_secret', client_secret);
    params.append('code', code);
    params.append('code_verifier', code_verifier);
    params.append('redirect_uri', redirect_uri);
    params.append('grant_type', 'authorization_code');

    console.log('Making request to Google...');

    const response = await axios.post(
      'https://oauth2.googleapis.com/token',
      params,
      { headers: { 'Content-Type': 'application/x-www-form-urlencoded' } }
    );

    console.log('Google response received:', response.status);
    return res.status(200).json(response.data);

  } catch (error) {
    console.log('Error occurred:', error.message);
    console.log('Error response:', error.response?.data);
    return res.status(500).json({
      error: error.response?.data || error.message,
      details: 'OAuth2 request failed'
    });
  }
}
