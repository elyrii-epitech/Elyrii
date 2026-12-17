import { createFactory } from 'hono/factory';
import { sValidator } from '@hono/standard-validator';
import { z } from 'zod';
import { PasswordResetService } from './password-reset.service';
import { PasswordResetRepository } from '../../repository/password-reset.repository';
import { PasswordResetMailer, type AvailableResetMailer } from './password-reset.mailer';

export default class PasswordResetController {
  private readonly factory = createFactory();
  private readonly service: PasswordResetService;
  constructor(private readonly mailer: AvailableResetMailer = new PasswordResetMailer()) {
    this.service = new PasswordResetService(new PasswordResetRepository(), mailer);
  }
  readonly request = this.factory.createHandlers(sValidator('json', z.object({email: z.email().max(254)})), async c => {
    c.header('Cache-Control', 'no-store');
    if (!this.mailer.available()) return c.json({message: 'La récupération est temporairement indisponible. Réessaie plus tard.'}, 503);
    // Uniform response and asynchronous delivery avoid account enumeration.
    // The DB enforces a per-account cooldown across all service instances.
    void this.service.request(c.req.valid('json').email).catch(() => console.error('[password-reset] Delivery or storage unavailable'));
    return c.json({message: 'Si ce compte existe, un code de récupération a été envoyé.'}, 202);
  });
  readonly confirm = this.factory.createHandlers(sValidator('json', z.object({code: z.string().regex(/^[A-Za-z0-9_-]{43}$/), password: z.string().min(12).max(128)})), async c => {
    const {code, password} = c.req.valid('json');
    c.header('Cache-Control', 'no-store');
    try {
      const ok = await this.service.confirm(code, password);
      return ok ? c.json({message: 'Mot de passe modifié. Reconnecte-toi.'}) : c.json({message: 'Code invalide ou expiré. Demande un nouveau code.'}, 400);
    } catch {
      console.error('[password-reset] Storage unavailable');
      return c.json({message: 'La récupération est temporairement indisponible. Réessaie plus tard.'}, 503);
    }
  });
}
