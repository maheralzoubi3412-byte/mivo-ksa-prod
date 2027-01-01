import { Injectable } from '@nestjs/common';
import { LlmService } from '../llm/llm.service';
import { WeatherService } from '../weather/weather.service';
import { fixKeyboardLayout } from '../classify/keyboard-layout';
import { marketTime } from '../common/utils/market-time.util';
import { brandFor } from '../common/constants/brands';
import { buildComposePrompt } from './constants/compose.constants';
import { ComposeRequestDto } from './dto/compose-request.dto';
import { clampForMood, isGrounded, plainReply, replyFacts } from './reply-facts';

@Injectable()
export class ComposeService {
  constructor(
    private readonly llm: LlmService,
    private readonly weather: WeatherService,
  ) {}

  async compose(sent: ComposeRequestDto) {
    const dto = { ...sent, message: fixKeyboardLayout(sent.message) };
    const brand = brandFor(sent.brand);
    const time = marketTime();
    // Only *notable* weather is passed on. Telling a Riyadh user it's hot in
    // August is not information, and a model handed a temperature every time
    // will find a way to mention it every time.
    const weather =
      dto.lat !== undefined && dto.lng !== undefined ? await this.weather.getFor(dto.lat, dto.lng) : null;

    const facts = replyFacts(dto);
    const userPayload = {
      message: dto.message,
      intentKind: dto.intentKind,
      intentLabel: dto.intentLabel,
      ...facts,
      history: (dto.history || []).slice(-10),
      timeOfDay: time.ramadan ? `${time.part}، رمضان` : time.part,
      ...(weather?.notable ? { weather: weather.descriptionAr } : {}),
      ...(dto.mood && dto.mood !== 'neutral' ? { mood: dto.mood } : {}),
    };

    // Never an error: the search worked, so the customer gets a true sentence
    // about it even when the model is down or wrote something that isn't.
    let reply = '';
    try {
      const { content } = await this.llm.complete({
        purpose: 'compose',
        messages: [
          { role: 'system', content: buildComposePrompt(brand) },
          { role: 'user', content: JSON.stringify(userPayload) },
        ],
        // Warm enough that two hungry customers don't read the same line;
        // isGrounded catches it when the variety goes too far.
        temperature: 0.6,
        // gpt-oss thinks inside this budget: at 90, a reply to an angry
        // customer was cut off mid-JSON. Brevity is clampForMood's job.
        maxTokens: 450,
      });
      const parsed = JSON.parse(content);
      reply = typeof parsed?.reply === 'string' ? clampForMood(parsed.reply.trim(), dto.mood) : '';
    } catch (e: any) {
      console.warn(`[compose] plain reply used: ${e?.response?.error ?? e?.message ?? e}`);
    }

    if (!reply || !isGrounded(reply, dto, facts)) reply = plainReply(dto, facts);

    return { reply };
  }
}
