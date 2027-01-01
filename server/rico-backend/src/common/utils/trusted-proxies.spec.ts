import express from 'express';
import { AddressInfo } from 'node:net';
import { Server } from 'node:http';
import { TRUSTED_PROXIES } from './trusted-proxies';

describe('TRUSTED_PROXIES', () => {
  let server: Server;
  const ipFor = async (forwarded: string) => {
    const { port } = server.address() as AddressInfo;
    const response = await fetch(`http://127.0.0.1:${port}/`, { headers: { 'X-Forwarded-For': forwarded } });
    return response.text();
  };

  beforeAll((done) => {
    const app = express();
    app.set('trust proxy', TRUSTED_PROXIES);
    app.get('/', (req, res) => void res.send(req.ip));
    server = app.listen(0, '127.0.0.1', done);
  });
  afterAll((done) => void server.close(done));

  it('finds the customer behind Cloudflare and the load balancer', async () => {
    expect(await ipFor('5.42.1.9, 172.68.10.4')).toBe('5.42.1.9');
    expect(await ipFor('5.42.1.9, 172.68.10.4, 10.220.3.7')).toBe('5.42.1.9');
    expect(await ipFor('2a02:cb80::9, 2400:cb00::1, 10.220.3.7')).toBe('2a02:cb80::9');
  });

  it('ignores an address the client wrote itself', async () => {
    expect(await ipFor('9.9.9.9, 5.42.1.9, 172.68.10.4, 10.220.3.7')).toBe('5.42.1.9');
  });
});
