import { randomBytes } from 'node:crypto';
import { Body, Controller, Get, NotFoundException, Param, Post, Req, Res } from '@nestjs/common';
import { Request, Response } from 'express';
import { CastVoteDto, CreateVoteDto } from './vote.dto';
import { voteGoneHtml, voteHtml } from './vote.html';
import { VOTE_LIFETIME_SECONDS } from './vote.schema';
import { VoteService } from './vote.service';

const VOTER_COOKIE = 'vote_id';

/// A random number per browser: enough to count one vote each, and it says
/// nothing about whose browser it is.
function voterIn(req: Request): string | null {
  return /(?:^|;\s*)vote_id=([0-9a-f]{32})(?:;|$)/.exec(req.headers.cookie ?? '')?.[1] ?? null;
}

@Controller('vote')
export class VoteController {
  constructor(private readonly votes: VoteService) {}

  @Post()
  async create(@Body() dto: CreateVoteDto) {
    const code = await this.votes.create(dto);
    return { code, path: `/vote/${code}` };
  }

  @Get(':code/results')
  async results(@Param('code') code: string) {
    const { options, total } = await this.votes.results(code);
    return { total, options: options.map(({ name, votes }) => ({ name, votes })) };
  }

  @Get(':code')
  async page(@Param('code') code: string, @Req() req: Request, @Res() res: Response) {
    res.setHeader('Content-Type', 'text/html; charset=utf-8');
    res.setHeader('Cache-Control', 'no-store');
    res.setHeader('Content-Security-Policy', "default-src 'none'; style-src 'unsafe-inline'; form-action 'self'; base-uri 'none'");
    try {
      res.send(voteHtml(code, await this.votes.results(code, voterIn(req))));
    } catch (e) {
      if (!(e instanceof NotFoundException)) throw e;
      res.status(404).send(voteGoneHtml());
    }
  }

  @Post(':code')
  async cast(@Param('code') code: string, @Body() dto: CastVoteDto, @Req() req: Request, @Res() res: Response) {
    const voter = voterIn(req) ?? randomBytes(16).toString('hex');
    try {
      await this.votes.cast(code, voter, dto.option);
      res.cookie(VOTER_COOKIE, voter, {
        httpOnly: true,
        sameSite: 'lax',
        secure: process.env.NODE_ENV === 'production',
        maxAge: VOTE_LIFETIME_SECONDS * 1000,
        path: '/vote',
      });
    } catch (e) {
      // The page they are sent back to says it is gone.
      if (!(e instanceof NotFoundException)) throw e;
    }
    res.redirect(303, `/vote/${encodeURIComponent(code)}`);
  }
}
