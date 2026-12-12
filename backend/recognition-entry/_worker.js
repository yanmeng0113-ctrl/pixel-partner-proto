// Pages entry for networks where the default workers.dev hostname is unreachable.
// Pass the original request through once so the recognizer still owns CORS,
// per-client limits, the daily budget and the response contract.
export default {
  fetch(request, env) {
    return env.RECOGNIZER.fetch(request);
  },
};
