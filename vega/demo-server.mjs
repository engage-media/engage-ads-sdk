import {readFileSync} from 'node:fs';
import {listen} from '../contracts/mock-server/server.js';

const routes = new Map([['/tv', 'demo.html'], ['/engage-tv.mjs', 'engage-tv.mjs'], ['/auction.mjs', 'auction.mjs']]);
const scenario = process.argv[2];
const instance = await listen(8794, '127.0.0.1', {
  serveDemo(request, response, path) {
    if (path.startsWith('/media/')) console.log('Media', path);
    if (request.method === 'POST' && /^\/demo-event\/[a-zA-Z0-9]{1,32}$/.test(path)) {
      console.log('EngageTV', path.split('/').pop());
      response.writeHead(204);
      response.end();
      return true;
    }
    if (scenario && path === '/tv' && !request.url.includes('?')) {
      const location = scenario === 'back' ? '/tv?case=back' : '/tv?test&case=' + encodeURIComponent(scenario);
      response.writeHead(302, {location});
      response.end();
      return true;
    }
    if (request.method !== 'GET' || !routes.has(path)) return false;
    const file = routes.get(path);
    const data = readFileSync(new URL(file, import.meta.url));
    response.writeHead(200, {'content-type': file.endsWith('.html') ? 'text/html; charset=utf-8' : 'text/javascript',
      'cache-control': 'no-store'});
    response.end(data);
    console.log('Served', path);
    return true;
  }
});
console.log('Vega demo at', instance.origin + '/tv');
