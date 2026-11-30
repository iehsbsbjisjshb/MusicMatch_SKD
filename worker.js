export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    const isLocal = url.hostname === 'localhost' || url.hostname === '127.0.0.1';
    if (!isLocal && (url.protocol === 'http:' || url.hostname === 'www.musicmatch.bond')) {
      url.protocol = 'https:';
      if (url.hostname === 'www.musicmatch.bond') {
        url.hostname = 'musicmatch.bond';
      }
      return Response.redirect(url.toString(), 301);
    }
    return env.ASSETS.fetch(request);
  },
};
