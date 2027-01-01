import { INestApplication, ValidationPipe } from '@nestjs/common';
import { MongooseModule } from '@nestjs/mongoose';
import { Test } from '@nestjs/testing';
import { MongoMemoryServer } from 'mongodb-memory-server';
import { AddressInfo } from 'node:net';
import { countLabel } from './vote.html';
import { Vote, VoteSchema } from './vote.schema';
import { VoteController } from './vote.controller';
import { VoteService } from './vote.service';

describe('group vote', () => {
  let mongod: MongoMemoryServer;
  let app: INestApplication;
  let base: string;

  beforeAll(async () => {
    mongod = await MongoMemoryServer.create();
    const ref = await Test.createTestingModule({
      imports: [MongooseModule.forRoot(mongod.getUri()), MongooseModule.forFeature([{ name: Vote.name, schema: VoteSchema }])],
      controllers: [VoteController],
      providers: [VoteService],
    }).compile();
    app = ref.createNestApplication();
    app.useGlobalPipes(new ValidationPipe({ transform: true, whitelist: true, transformOptions: { enableImplicitConversion: true } }));
    await app.listen(0, '127.0.0.1');
    base = `http://127.0.0.1:${(app.getHttpServer().address() as AddressInfo).port}/vote`;
  }, 60_000);

  afterAll(async () => {
    await app?.close();
    await mongod?.stop();
  }, 60_000);

  const place = (name: string, over: object = {}) => ({ name, lat: 31.95, lng: 35.91, ...over });
  const post = (options: object[]) =>
    fetch(base, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ options }) });
  const json = async (res: Response) => (await res.json()) as any;
  const start = async (...options: object[]) => `${base}/${(await json(await post(options))).code}`;
  const cast = (url: string, option: number | string, cookie = '') =>
    fetch(url, { method: 'POST', redirect: 'manual', headers: { 'Content-Type': 'application/x-www-form-urlencoded', cookie }, body: `option=${option}` });
  const tally = async (url: string) => (await json(await fetch(`${url}/results`))).options.map((o: any) => o.votes);

  it('counts one vote a browser, and lets it change its mind', async () => {
    const url = await start(place('هاشم'), place('القدس'));
    const first = await cast(url, 0);
    expect(first.status).toBe(303);
    const cookie = first.headers.get('set-cookie')!.split(';')[0];
    await cast(url, 1);
    expect(await tally(url)).toEqual([1, 1]);
    await cast(url, 1, cookie);
    expect(await tally(url)).toEqual([0, 2]);

    const page = await (await fetch(url, { headers: { cookie } })).text();
    expect(page).toContain('هذا اختيارك');
    expect(page).toContain('للحين متقدّم: القدس');
    expect(page).toContain('http-equiv="refresh"');
    // Someone who hasn't voted keeps the page still while they read it.
    expect(await (await fetch(url)).text()).not.toContain('http-equiv="refresh"');
  });

  it('counts friends who tap at the same moment', async () => {
    const url = await start(place('هاشم'), place('القدس'));
    await Promise.all(Array.from({ length: 12 }, (_, i) => cast(url, i % 2)));
    expect(await tally(url)).toEqual([6, 6]);
  });

  it('ignores a choice that is not on the list', async () => {
    const url = await start(place('هاشم'), place('القدس'));
    await cast(url, 3);
    expect((await cast(url, 'x')).status).toBe(400);
    expect(await tally(url)).toEqual([0, 0]);
  });

  it('shows names as text and takes no links', async () => {
    const url = await start(place('<script>alert(1)</script>'), place('مطعم "أ"', { address: 'جبل <b>عمان' }));
    const res = await fetch(url);
    const page = await res.text();
    expect(page).not.toMatch(/<script|<b>/);
    expect(res.headers.get('content-security-policy')).toContain("default-src 'none'");
    expect((await post([place('اربح https://x.test'), place('ب')])).status).toBe(400);
    expect((await post([place('أ')])).status).toBe(400);
  });

  it('says so when the vote is gone', async () => {
    const res = await fetch(`${base}/nope`);
    expect(res.status).toBe(404);
    expect(await res.text()).toContain('هالتصويت خلص');
    expect((await fetch(`${base}/nope/results`)).status).toBe(404);
  });

  it('counts in Arabic', () => expect([0, 1, 2, 3, 11].map(countLabel)).toEqual(['ولا صوت', 'صوت واحد', 'صوتين', '3 أصوات', '11 صوت']));
});
