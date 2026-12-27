import { test } from 'node:test';
import assert from 'node:assert/strict';
import { nextStep, pagesFor, dictionaries, errorKey, type Membership, type Context } from '../src';

const m = (o: Partial<Membership> = {}): Membership => ({ organization_id: 'o', organization_name: 'Test', member_id: 'm', status: 'active', roles: ['employee'], permissions: [], mfa_required: false, ...o });
const ctx = (x?: Membership): Context => ({ profile: null, memberships: x ? [x] : [] });
const base = { needsPassword: false, factorId: null };

test('zonder sessie naar login', () => assert.equal(nextStep({ ...base, session: null, context: null }), 'login'));
test('zonder lidmaatschap geen toegang', () => assert.equal(nextStep({ ...base, session: { aal: 'aal1' }, context: ctx() }), 'no_access'));
test('beheerder zonder factor moet 2FA instellen', () => assert.equal(nextStep({ ...base, session: { aal: 'aal1' }, context: ctx(m({ mfa_required: true })) }), 'mfa_enroll'));
test('bestaande factor moet worden geverifieerd', () => assert.equal(nextStep({ ...base, factorId: 'f', session: { aal: 'aal1' }, context: ctx(m()) }), 'mfa_verify'));
test('herstellink omzeilt 2FA niet', () => assert.equal(nextStep({ needsPassword: true, factorId: 'f', session: { aal: 'aal1' }, context: ctx(m()) }), 'mfa_verify'));
test('medewerker zonder 2FA komt in de app', () => assert.equal(nextStep({ ...base, session: { aal: 'aal1' }, context: ctx(m()) }), 'app'));
test('medewerker ziet geen loon of gebruikers', () => { const p = pagesFor(m()); assert.ok(!p.includes('payroll') && !p.includes('users') && !p.includes('employees')); });
test('directeur ziet gebruikersbeheer', () => assert.ok(pagesFor(m({ permissions: ['users.manage'] })).includes('users')));
test('alle vertalingen zijn gevuld', () => { for (const d of Object.values(dictionaries)) assert.ok(Object.values(d).every((v) => v.trim())); });
test('onbekende fout lekt geen details', () => assert.equal(errorKey('relation xyz does not exist'), 'err_generic'));
