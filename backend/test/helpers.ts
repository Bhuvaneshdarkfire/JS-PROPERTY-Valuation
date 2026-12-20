import { INestApplication } from '@nestjs/common';
import { Test } from '@nestjs/testing';
import request from 'supertest';
import { AppModule } from '../src/app.module';
import { configureApp } from '../src/bootstrap';
import { PrismaService } from '../src/prisma/prisma.service';

export const PASSWORD = process.env.SEED_DEFAULT_PASSWORD ?? 'ChangeMe@123';
export const ADMIN = process.env.SEED_ADMIN_EMAIL ?? 'admin@dpb.local';

export async function createTestApp(): Promise<{ app: INestApplication; prisma: PrismaService }> {
  const mod = await Test.createTestingModule({ imports: [AppModule] }).compile();
  const app = configureApp(mod.createNestApplication());
  await app.init();
  return { app, prisma: app.get(PrismaService) };
}

export async function login(app: INestApplication, email: string, password = PASSWORD) {
  const res = await request(app.getHttpServer()).post('/api/v1/auth/login').send({ email, password }).expect(200);
  return res.body as { accessToken: string; refreshToken: string; user: { id: string; role: string } };
}

export const api = (app: INestApplication, token?: string) => {
  const srv = app.getHttpServer();
  const wrap = (r: request.Test) => (token ? r.set('Authorization', `Bearer ${token}`) : r);
  return {
    get: (u: string) => wrap(request(srv).get(`/api/v1${u}`)),
    post: (u: string) => wrap(request(srv).post(`/api/v1${u}`)),
    patch: (u: string) => wrap(request(srv).patch(`/api/v1${u}`)),
    put: (u: string) => wrap(request(srv).put(`/api/v1${u}`)),
    delete: (u: string) => wrap(request(srv).delete(`/api/v1${u}`)),
  };
};
