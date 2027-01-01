// Render's free plan puts the server to sleep after 15 minutes without a
// request, and the next customer then waits about a minute. This asks for the
// health route often enough that it never gets there. It also keeps the timer
// that sweeps unanswered orders running while no customer is online.
export default {
  async scheduled(_event, env) {
    const response = await fetch(env.PING_URL, { headers: { 'User-Agent': 'mivo-keepalive' } });
    await response.body?.cancel();
    if (!response.ok) throw new Error(`server answered ${response.status}`);
  },
};
