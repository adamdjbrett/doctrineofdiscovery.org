import { handleOai } from '../lib/oai.js';

export default {
  async fetch(request) {
    const url = new URL(request.url);
    if (!/^\/oai\/?$/.test(url.pathname)) return fetch(request);
    // Read the catalog from this deployment so static updates need no Worker rebuild.
    try {
      const response = await fetch('https://www.doctrineofdiscovery.org/oai/records.json');
      if (response.ok) return await handleOai(request, await response.json());
    } catch (error) {
      console.error('OAI request failed', error);
    }
    return new Response('Metadata catalog unavailable.', { status: 503 });
  },
};
