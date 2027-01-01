import { MiddlewareConsumer, Module, NestModule, RequestMethod } from '@nestjs/common';
import { MongooseModule } from '@nestjs/mongoose';
import cors from 'cors';
import { castVoteLimiter, createVoteLimiter } from '../common/middleware/rate-limiters';
import { VoteController } from './vote.controller';
import { Vote, VoteSchema } from './vote.schema';
import { VoteService } from './vote.service';

@Module({
  imports: [MongooseModule.forFeature([{ name: Vote.name, schema: VoteSchema }])],
  controllers: [VoteController],
  providers: [VoteService],
})
export class VoteModule implements NestModule {
  configure(consumer: MiddlewareConsumer) {
    consumer.apply(cors()).forRoutes({ path: 'vote', method: RequestMethod.POST }, { path: 'vote/:code/results', method: RequestMethod.GET });
    consumer.apply(createVoteLimiter).forRoutes({ path: 'vote', method: RequestMethod.POST });
    consumer.apply(castVoteLimiter).forRoutes({ path: 'vote/:code', method: RequestMethod.POST });
  }
}
