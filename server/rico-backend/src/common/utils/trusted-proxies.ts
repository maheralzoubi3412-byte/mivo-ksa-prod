/**
 * Whose word to take for where a request came from (Express `trust proxy`).
 *
 * Render puts Cloudflare and its own load balancer in front of the server, so
 * X-Forwarded-For holds the customer's address followed by theirs. Trusting a
 * fixed number of hops made req.ip one of those proxies, and every customer
 * then shared a single rate-limit counter. Naming the proxies instead gives
 * the last address that is not one of them: right however many there are, and
 * an address the client wrote into the header itself is never reached.
 *
 * The public ranges are Cloudflare's: https://www.cloudflare.com/ips/
 */
export const TRUSTED_PROXIES = [
  'loopback',
  'linklocal',
  'uniquelocal',
  '173.245.48.0/20',
  '103.21.244.0/22',
  '103.22.200.0/22',
  '103.31.4.0/22',
  '141.101.64.0/18',
  '108.162.192.0/18',
  '190.93.240.0/20',
  '188.114.96.0/20',
  '197.234.240.0/22',
  '198.41.128.0/17',
  '162.158.0.0/15',
  '104.16.0.0/13',
  '104.24.0.0/14',
  '172.64.0.0/13',
  '131.0.72.0/22',
  '2400:cb00::/32',
  '2606:4700::/32',
  '2803:f800::/32',
  '2405:b500::/32',
  '2405:8100::/32',
  '2a06:98c0::/29',
  '2c0f:f248::/32',
];
