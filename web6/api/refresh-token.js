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

  const { refresh_token } = body;

  if (!refresh_token) {
    console.log('Missing refresh_token parameter:', body);
    return res.status(400).json({ error: 'Missing refresh_token parameter' });
  }

  const client_id = process.env.CLIENT_ID;
  const client_secret = process.env.CLIENT_SECRET;

  if (!client_secret) {
    console.log('CLIENT_SECRET environment variable not set');
    return res.status(500).json({ error: 'Server configuration error' });
  }

  try {
    const params = new URLSearchParams();
    params.append('client_id', client_id);
    params.append('client_secret', client_secret);
    params.append('refresh_token', refresh_token);
    params.append('grant_type', 'refresh_token');

    console.log('Making refresh token request to Google...');

    const response = await axios.post(
      'https://oauth2.googleapis.com/token',
      params,
      { headers: { 'Content-Type': 'application/x-www-form-urlencoded' } }
    );

    console.log('Refresh token response status:', response.status);
    console.log('Refresh token response data:', response.data);

    return res.status(200).json(response.data);
  } catch (error) {
    console.log('Google refresh token error:', error.response?.data || error.message);
    
    // Check for specific Google errors that indicate revoked permissions
    const errorData = error.response?.data;
    if (errorData && (errorData.error === 'invalid_grant' || errorData.error === 'invalid_client')) {
      console.log('Permanent failure detected - user likely revoked permissions');
      return res.status(400).json({
        error: errorData.error,
        error_description: errorData.error_description || 'Token has been revoked',
        permanent_failure: true
      });
    }
    
    return res.status(500).json({
      error: error.response?.data || error.message,
      permanent_failure: false
    });
  }
}
