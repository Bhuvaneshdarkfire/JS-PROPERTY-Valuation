import { registerDecorator, ValidationOptions } from 'class-validator';

/** Plain JSON object whose serialized size is below `maxBytes`. */
export function IsJsonObject(maxBytes = 20_000, options?: ValidationOptions) {
  return (object: object, propertyName: string) =>
    registerDecorator({
      name: 'isJsonObject',
      target: object.constructor,
      propertyName,
      options: { message: `${propertyName} must be an object under ${maxBytes} bytes`, ...options },
      validator: {
        validate: (v: unknown) =>
          typeof v === 'object' && v !== null && !Array.isArray(v) && Buffer.byteLength(JSON.stringify(v)) <= maxBytes,
      },
    });
}
