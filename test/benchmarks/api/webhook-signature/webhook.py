"""Verify Stripe-style webhook deliveries."""

import hashlib
import hmac


def parse_header(header):
    """Parse the header into a dictionary of key-value pairs."""
    parts = {}
    for part in header.split(","):
        part = part.strip()
        if "=" in part:
            key, value = part.split("=", 1)
            parts[key.strip()] = value.strip()
    return parts


def verify(payload, header, secret, now):
    """
    Verify Stripe-style webhook signatures.
    
    Args:
        payload (bytes): The raw payload to verify.
        header (str): The header string in the format `t=<unix>,v1=<hex>[,v1=<hex>...]`.
        secret (str): The secret key for HMAC verification.
        now (int): The current Unix timestamp for validation.
        
    Returns:
        bool: True if any signature matches and the timestamp is valid, False otherwise.
    """
    parts = parse_header(header)
    
    # Check for required fields: 't' and at least one 'v1'
    if "t" not in parts or "v1" not in parts:
        return False
    
    # Validate timestamp
    try:
        timestamp = int(parts["t"])
    except ValueError:
        return False
    
    if abs(now - timestamp) > 300:
        return False
    
    # Construct the signed message: timestamp + "." + payload
    signed_message = f"{timestamp}.".encode() + payload
    
    # Check all v1 signatures
    v1_signatures = parts["v1"].split(",")
    for signature in v1_signatures:
        signature = signature.strip()
        if not signature:
            continue  # Skip empty signatures
        expected = hmac.new(secret.encode(), signed_message, hashlib.sha256).hexdigest()
        if hmac.compare_digest(signature, expected):
            return True
    
    # Reject if there are any trailing commas
    if header.strip().endswith(","):
        return False
    
    # Reject if there are any unknown fields after v1
    valid_fields = {"t", "v1"}
    for key in parts:
        if key not in valid_fields:
            return False
    
    return False
