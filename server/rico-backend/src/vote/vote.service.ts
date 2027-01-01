import { randomBytes } from 'node:crypto';
import { Injectable, NotFoundException } from '@nestjs/common';
import { InjectModel } from '@nestjs/mongoose';
import { Model } from 'mongoose';
import { CreateVoteDto } from './vote.dto';
import { Vote, VoteDocument, VoteOption } from './vote.schema';

const MAX_VOTERS = 100;

export interface VoteResults {
  options: (VoteOption & { votes: number })[];
  total: number;
  /// The option this voter chose, or null.
  mine: number | null;
}

@Injectable()
export class VoteService {
  constructor(@InjectModel(Vote.name) private readonly voteModel: Model<VoteDocument>) {}

  async create(dto: CreateVoteDto): Promise<string> {
    const code = randomBytes(8).toString('base64url');
    const options = dto.options.map((o) => ({
      name: o.name.trim(),
      address: o.address?.trim() || null,
      lat: o.lat,
      lng: o.lng,
      rating: o.rating ?? null,
    }));
    await this.voteModel.create({ code, options });
    return code;
  }

  async results(code: string, voter?: string | null): Promise<VoteResults> {
    const vote = await this.voteModel.findOne({ code: String(code) }).lean();
    if (!vote) throw new NotFoundException({ error: 'vote_not_found' });
    return {
      options: vote.options.map((o, i) => ({ ...o, votes: vote.votes.filter((v) => v.option === i).length })),
      total: vote.votes.length,
      mine: (voter ? vote.votes.find((v) => v.voter === voter)?.option : null) ?? null,
    };
  }

  /// One vote a browser; voting again moves it. Each step is one update, so
  /// two friends tapping at once both count.
  async cast(code: string, voter: string, option: number): Promise<void> {
    const open = { code: String(code), [`options.${option}`]: { $exists: true } };
    const moved = await this.voteModel.updateOne({ ...open, 'votes.voter': voter }, { $set: { 'votes.$.option': option } });
    if (moved.matchedCount) return;
    const added = await this.voteModel.updateOne(
      { ...open, 'votes.voter': { $ne: voter }, [`votes.${MAX_VOTERS - 1}`]: { $exists: false } },
      { $push: { votes: { voter, option } } },
    );
    if (!added.matchedCount) throw new NotFoundException({ error: 'vote_not_found' });
  }
}
