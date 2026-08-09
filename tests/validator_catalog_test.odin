package tests

// The validator catalog (Task 15a): the pure-regex aliases of
// text.matches and the composites built over text.matches/text.checksum/
// value.in_set/codec.json_parse. Every row below wraps the task under test
// in validate.rule, seeds the run context with one sample at a time, and
// asserts pass/fail plus (on failure) that the finding names the expected
// rule id. Checksummed samples (credit_card, iban, isbn, imei) were
// verified against reference Python implementations of Luhn, mod97,
// mod11, and EAN-13 before being hardcoded here — see
// task-15a-report.md's verification transcript.
//
// Every fixture also asserts the finding's path (the harness authored it,
// so anything else is invented) and that the finding carries no
// parameters — including the parameterized composites, whose argument is
// bound at compile time into the expansion and never reaches the bag.
//
// The rows at the end of the fixture list are smoke coverage: one accepted
// and one rejected sample for every registered alias and composite that
// had none anywhere in the suite. The three host-driven ones
// (request.put/patch/delete) live in http_test.odin instead, since they
// need a recording host rather than a text sample.

import "core:strings"
import "core:testing"

import "../engine"

Validator_Fixture :: struct {
	task:         string, // dotted task name, e.g. "text.email"
	rule:         string, // the rule id validate.rule (and messages/catalog.odin) use for it
	extra_fields: string, // extra JSON object fields appended verbatim (e.g. `, "brand": "visa"`), or "" for none
	// Used verbatim as validate.rule's "check" object when set, with every
	// SAMPLE token replaced by the context.get that reads the seeded
	// sample. The default shape — the task applied to a "value" field — is
	// wrong for the measuring and path-reading aliases, whose output is a
	// number or an arbitrary value rather than a toggle; those wrap
	// themselves in a guard here.
	check_source: string,
	valid:        []engine.Value,
	invalid:      []engine.Value,
}

// The context.get that every fixture's check reads its sample from.
@(private = "file")
SAMPLE_GETTER :: `{"type": "context.get", "key": {"type": "value.text", "value": "sample"}}`

// The path every fixture authors into its validate.rule. The harness owns
// it, so a finding that reports anything else is reporting a path it
// invented — asserted on every invalid sample below.
@(private = "file")
FIXTURE_PATH :: "sample"

@(test)
test_validator_catalog :: proc(t: ^testing.T) {
	long_domain_label_run := build_long_domain(t)

	// Sample values for the fixtures whose input is not text. Built here
	// because a list or a dictionary value cannot be spelled inline in the
	// fixture array literal.
	two_element_list := make([]engine.Value, 2, context.temp_allocator)
	two_element_list[0] = "first"
	two_element_list[1] = "second"
	one_element_list := make([]engine.Value, 1, context.temp_allocator)
	one_element_list[0] = "only"
	two_entry_dictionary := make(map[string]engine.Value, context.temp_allocator)
	two_entry_dictionary["name"] = "ok"
	two_entry_dictionary["other"] = "x"
	one_entry_dictionary := make(map[string]engine.Value, context.temp_allocator)
	one_entry_dictionary["name"] = "no"

	fixtures := []Validator_Fixture {
		{
			task = "text.uuid",
			rule = "uuid",
			valid = {
				"550e8400-e29b-41d4-a716-446655440000",
				"6ba7b810-9dad-11d1-80b4-00c04fd430c8",
				"f47ac10b-58cc-4372-a567-0e02b2c3d479",
			},
			invalid = {"not-a-uuid", "550e8400-e29b-41d4-a716-44665544000", "650e8400-e29b-01d4-a716-446655440000"},
		},
		{
			task = "text.slug",
			rule = "slug",
			valid = {"hello-world", "abc123", "a"},
			invalid = {"Hello-World", "-leading", "trailing-"},
		},
		{
			task = "text.hex_color",
			rule = "hex_color",
			valid = {"#fff", "#FFAA00", "#123abc"},
			invalid = {"fff", "#12345", "#gggggg"},
		},
		{
			task = "text.semantic_version",
			rule = "semantic_version",
			valid = {"1.0.0", "2.1.3-alpha.1", "1.0.0+build.5"},
			invalid = {"1.0", "01.0.0", "1.0.0.0"},
		},
		{
			task = "text.mac_address",
			rule = "mac_address",
			valid = {"01:23:45:67:89:ab", "01-23-45-67-89-AB", "AA:BB:CC:DD:EE:FF"},
			invalid = {"01:23:45:67:89", "01:23:45:67:89:zz", "0123.4567.89ab"},
		},
		{
			task = "text.email",
			rule = "email",
			valid = {"test@example.com", "user.name+tag@sub.example.co", "a@b.io"},
			invalid = {"not-an-email", "missing@domain", "@example.com"},
		},
		{
			task = "text.tld",
			rule = "tld",
			valid = {"com", "IO", "travel"},
			invalid = {"c", "co2", ""},
		},
		{
			task = "text.ip_v4",
			rule = "ip_v4",
			valid = {"192.168.1.1", "0.0.0.0", "255.255.255.255"},
			invalid = {"256.1.1.1", "1.2.3", "1.2.3.4.5"},
		},
		{
			task = "text.ip_v6",
			rule = "ip_v6",
			valid = {"2001:0db8:85a3:0000:0000:8a2e:0370:7334", "::1", "2001:db8::8a2e:370:7334"},
			invalid = {"not:an:ipv6", "192.168.1.1", "12345:db8::1"},
		},
		{
			task = "text.ip",
			rule = "ip",
			extra_fields = `, "version": "4"`,
			valid = {"192.168.1.1", "10.0.0.1", "172.16.0.1"},
			invalid = {"::1", "2001:db8::1", "not-an-ip"},
		},
		{
			task = "text.ip",
			rule = "ip",
			extra_fields = `, "version": "6"`,
			valid = {"::1", "2001:db8::8a2e:370:7334", "2001:0db8:85a3:0000:0000:8a2e:0370:7334"},
			invalid = {"192.168.1.1", "10.0.0.1", "not-an-ip"},
		},
		{
			task = "text.ip",
			rule = "ip",
			valid = {"192.168.1.1", "::1", "2001:db8::8a2e:370:7334"},
			invalid = {"not-an-ip", "999.999.999.999", "abcd"},
		},
		{
			task = "text.url",
			rule = "url",
			valid = {"https://example.com", "http://example.com/path?query=1", "ftp://files.example.com/a/b"},
			invalid = {"not a url", "example.com", "http:/example.com"},
		},
		{
			task = "text.domain",
			rule = "domain",
			valid = {"example.com", "sub.example.co.uk", "a-b.io"},
			invalid = {"-example.com", "example..com", long_domain_label_run},
		},
		{
			task = "text.credit_card",
			rule = "credit_card",
			valid = {"4111111111111111", "4111 1111 1111 1111", "5555555555554444"},
			invalid = {"abcd-efgh-ijkl-mnop", "4111111111111112", "123"},
		},
		{
			task = "text.credit_card",
			rule = "credit_card",
			extra_fields = `, "brand": "visa"`,
			valid = {"4111111111111111", "4012888888881881", "4222222222222"},
			invalid = {"5555555555554444", "4111111111111112", "not-a-card"},
		},
		{
			task = "text.credit_card",
			rule = "credit_card",
			extra_fields = `, "brand": "mastercard"`,
			valid = {"5555555555554444", "5105105105105100", "2223003122003222"},
			invalid = {"4111111111111111", "5555555555554440", "abc"},
		},
		{
			task = "text.credit_card",
			rule = "credit_card",
			extra_fields = `, "brand": "amex"`,
			valid = {"378282246310005", "371449635398431", "340000000000009"},
			invalid = {"4111111111111111", "378282246310006", "abc"},
		},
		{
			task = "text.iban",
			rule = "iban",
			valid = {"GB82WEST12345698765432", "DE89370400440532013000", "FR1420041010050500013M02606"},
			invalid = {"GB82WEST12345698765431", "gb82west12345698765432", "not-an-iban"},
		},
		{
			task = "text.isbn",
			rule = "isbn",
			valid = {"0306406152", "9780306406157", "080442957X"},
			invalid = {"0306406153", "9780306406158", "1234567890123"},
		},
		{
			task = "text.isbn",
			rule = "isbn",
			extra_fields = `, "edition": "10"`,
			valid = {"0306406152", "080442957X", "0136091814"},
			invalid = {"0306406153", "9780306406157", "not-an-isbn"},
		},
		{
			task = "text.isbn",
			rule = "isbn",
			extra_fields = `, "edition": "13"`,
			valid = {"9780306406157", "9783161484100", "9780132350884"},
			invalid = {"9780306406158", "0306406152", "not-an-isbn"},
		},
		{
			task = "text.imei",
			rule = "imei",
			// Three distinct 15-digit numbers, each Luhn-valid — the third
			// used to repeat the first, which tested nothing twice.
			valid = {"490154203237518", "356938035643809", "869776032599180"},
			invalid = {"490154203237519", "12345678901234", "abcdefghijklmno"},
		},
		{
			task = "text.phone",
			rule = "phone",
			valid = {"+1 (555) 123-4567", "555-123-4567", "+44 20 7946 0958"},
			invalid = {"abc-def-ghij", "123", "phone: 12345678"},
		},
		{
			task = "text.postal_code",
			rule = "postal_code",
			extra_fields = `, "country": "US"`,
			valid = {"12345", "12345-6789", "00501"},
			invalid = {"1234", "ABCDE", "12345-678"},
		},
		{
			task = "text.postal_code",
			rule = "postal_code",
			extra_fields = `, "country": "GB"`,
			valid = {"SW1A 1AA", "M1 1AE", "EC1A 1BB"},
			invalid = {"SW1A1AA-EXTRA", "12345", "SW1A"},
		},
		{
			task = "text.postal_code",
			rule = "postal_code",
			extra_fields = `, "country": "DE"`,
			valid = {"10115", "99999", "01067"},
			invalid = {"1011", "ABCDE", "101150"},
		},
		{
			task = "text.postal_code",
			rule = "postal_code",
			extra_fields = `, "country": "CA"`,
			valid = {"K1A 0B1", "M5V 3L9", "K1A0B1"},
			invalid = {"12345", "K1A 0B1 EXTRA", "ABCDEF"},
		},
		{
			task = "text.postal_code",
			rule = "postal_code",
			extra_fields = `, "country": "JP"`,
			valid = {"100-0001", "1000001", "530-0001"},
			invalid = {"10000", "ABCDEFG", "100-00012"},
		},
		{
			task = "text.json",
			rule = "json",
			valid = {`{"a":1}`, `[1,2,3]`, "null"},
			invalid = {"not json", "{invalid}", ""},
		},
		{
			task = "text.country_code",
			rule = "country_code",
			valid = {"US", "DE", "BR"},
			invalid = {"ZZ", "us", "USA"},
		},
		{
			task = "text.currency_code",
			rule = "currency_code",
			valid = {"USD", "EUR", "XXX"},
			invalid = {"ZZZ", "usd", "EURO"},
		},
		{
			task = "text.language_code",
			rule = "language_code",
			valid = {"en", "pt", "zh"},
			invalid = {"zz", "EN", "eng"},
		},
		{
			task = "text.subdivision_code",
			rule = "subdivision_code",
			valid = {"US-CA", "DE-BE", "GB-ENG"},
			invalid = {"us-ca", "USCA", "US-CALIFORNIA"},
		},
		{
			task = "text.cpf",
			rule = "cpf",
			valid = {"104.332.181-00", "96001338914", "08386379499"},
			invalid = {"10433218101", "11111111111", "not-a-cpf"},
		},
		{
			task = "text.cnpj",
			rule = "cnpj",
			valid = {"02.654.235/1161-80", "55940781618408", "95931034131634"},
			invalid = {"02654235116181", "11111111111111", "not-a-cnpj"},
		},
		{
			task = "text.bsn",
			rule = "bsn",
			valid = {"475255343", "192832761", "483503058"},
			invalid = {"475255344", "000000000", "abcdefghi"},
		},
		{
			task = "text.pesel",
			rule = "pesel",
			valid = {"64139537673", "24238849691", "65328710127"},
			invalid = {"64139537674", "1234567890", "not-a-pesel"},
		},
		{
			task = "text.nip",
			rule = "nip",
			valid = {"269-166-97-86", "4801845140", "6270482816"},
			invalid = {"2691669787", "123456789", "not-a-nip"},
		},
		{
			task = "text.nif",
			rule = "nif",
			valid = {"489325289", "809570157", "430391170"},
			invalid = {"489325280", "12345678", "not-a-nif"},
		},
		{
			// Task 16 — the disposition table's gap-filling aliases and
			// composite: coverage for docs/validator-dispositions.md's
			// bic, roman_numeral, time, yes, no, ip_cidr, control,
			// graphical, not_blank rows.
			task = "text.bic",
			rule = "bic",
			valid = {"DEUTDEFF", "NEDSZAJJXXX", "RABONL2U"},
			invalid = {"DEUTDEFF5", "1EUTDEFF", "DE"},
		},
		{
			task = "text.roman_numeral",
			rule = "roman_numeral",
			valid = {"XIV", "MCMXCIV", "III"},
			invalid = {"IIII", "ABC", "MMMM"},
		},
		{
			task = "text.time",
			rule = "time",
			valid = {"09:30", "23:59:59", "00:00"},
			invalid = {"24:00", "9:30", "12:60"},
		},
		{
			task = "text.yes",
			rule = "yes",
			valid = {"y", "yes", "YES"},
			invalid = {"yeah", "no", "Yess"},
		},
		{
			task = "text.no",
			rule = "no",
			valid = {"n", "no", "NO"},
			invalid = {"nope", "yes", "N1"},
		},
		{
			task = "text.ip_cidr",
			rule = "ip_cidr",
			valid = {"192.168.1.0/24", "10.0.0.0/8", "0.0.0.0/0"},
			invalid = {"192.168.1.0", "192.168.1.0/33", "999.1.1.1/24"},
		},
		{
			task = "text.control",
			rule = "control",
			valid = {"\t", "\n", "\r"},
			invalid = {"a", " ", "\t "},
		},
		{
			task = "text.graphical",
			rule = "graphical",
			valid = {"abc", "123", "!@#"},
			invalid = {" ", "a b", "\t"},
		},
		{
			task = "text.not_blank",
			rule = "not_blank",
			valid = {"a", " a ", "hello"},
			invalid = {"", "   ", "\t\n"},
		},

		// --- smoke coverage for the rest of the registered catalog -------
		//
		// Every alias and composite the catalog registers now has at least
		// one accepted and one rejected sample somewhere in the suite. The
		// rows below are the ones that had none: the remaining charset and
		// casing aliases, the type guards, and the measuring/path-reading
		// aliases. (request.put/patch/delete, the other untested
		// composites, are host-driven and covered in http_test.odin.)
		{task = "text.alphanumeric", rule = "alphanumeric", valid = {"abc123", "Z9"}, invalid = {"abc-123", ""}},
		{task = "text.digit", rule = "digit", valid = {"0123", "9"}, invalid = {"12a", ""}},
		{task = "text.hexadecimal", rule = "hexadecimal", valid = {"deadBEEF", "0123456789abcdef"}, invalid = {"xyz", "12g"}},
		{task = "text.base64", rule = "base64", valid = {"aGVsbG8=", "YWJj"}, invalid = {"hello world", "%%%"}},
		{task = "text.punctuation", rule = "punctuation", valid = {"!?.", ","}, invalid = {"abc", "a!"}},
		{task = "text.whitespace", rule = "whitespace", valid = {" ", "\t \n"}, invalid = {"a", " a "}},
		{task = "text.printable", rule = "printable", valid = {"abc 123", "!?"}, invalid = {"\t", "a\n"}},
		{task = "text.vowel", rule = "vowel", valid = {"aei", "u"}, invalid = {"abc", "xyz"}},
		{task = "text.consonant", rule = "consonant", valid = {"bcd", "z"}, invalid = {"abc", "aei"}},
		{task = "text.lowercase", rule = "lowercase", valid = {"abc", "hello world"}, invalid = {"Abc", "ABC"}},
		{task = "text.uppercase", rule = "uppercase", valid = {"ABC", "HELLO WORLD"}, invalid = {"Abc", "abc"}},
		{task = "text.is_text", rule = "is_text", valid = {"abc", ""}, invalid = {f64(1), true}},
		{task = "list.is_list", rule = "is_list", valid = {two_element_list, one_element_list}, invalid = {"abc", f64(1)}},
		{
			task = "dictionary.is_dictionary",
			rule = "is_dictionary",
			valid = {two_entry_dictionary, one_entry_dictionary},
			invalid = {"abc", two_element_list},
		},
		{task = "value.is_toggle", rule = "is_toggle", valid = {true, false}, invalid = {"true", f64(1)}},
		// value.is_null reads its sample from value.null rather than the
		// context: a context key holding null and a context key that was
		// never seeded are the same read, so a null sample would not prove
		// the alias did anything.
		{
			task = "value.is_null",
			rule = "is_null",
			check_source = `{"type": "logic.all", "conditions": [
				{"type": "value.is_null", "value": {"type": "value.null"}},
				{"type": "value.is_null", "value": SAMPLE}]}`,
			valid = {nil},
			invalid = {"abc", f64(1)},
		},
		{
			task = "text.length",
			rule = "length",
			check_source = `{"type": "guard.equal",
				"left": {"type": "text.length", "value": SAMPLE},
				"right": {"type": "value.number", "value": 3}}`,
			valid = {"abc", "xyz"},
			invalid = {"ab", "abcd"},
		},
		{
			task = "list.length",
			rule = "length",
			check_source = `{"type": "guard.equal",
				"left": {"type": "list.length", "value": SAMPLE},
				"right": {"type": "value.number", "value": 2}}`,
			valid = {two_element_list},
			invalid = {one_element_list},
		},
		{
			task = "dictionary.length",
			rule = "length",
			check_source = `{"type": "guard.equal",
				"left": {"type": "dictionary.length", "value": SAMPLE},
				"right": {"type": "value.number", "value": 2}}`,
			valid = {two_entry_dictionary},
			invalid = {one_entry_dictionary},
		},
		{
			task = "list.get",
			rule = "get",
			check_source = `{"type": "guard.equal",
				"left": {"type": "list.get", "value": SAMPLE, "path": {"type": "value.text", "value": "0"}},
				"right": {"type": "value.text", "value": "first"}}`,
			valid = {two_element_list},
			invalid = {one_element_list},
		},
		{
			task = "dictionary.get",
			rule = "get",
			check_source = `{"type": "guard.equal",
				"left": {"type": "dictionary.get", "value": SAMPLE, "path": {"type": "value.text", "value": "name"}},
				"right": {"type": "value.text", "value": "ok"}}`,
			valid = {two_entry_dictionary},
			invalid = {one_entry_dictionary},
		},
	}

	for fixture in fixtures {
		// core:fmt's tprintf treats a bare "{" in its format string as the
		// start of a "{index:verb}" interpolation directive (see
		// core/fmt/fmt.odin around its '{' case) — it is NOT a passthrough
		// literal the way it is in most templating. JSON is all braces, so
		// building this source with tprintf silently corrupts it
		// ("%!(MISSING CLOSE BRACE)"); concatenation is the only safe way
		// to splice fields into a JSON literal here.
		check := strings.concatenate(
			{`{"type": "`, fixture.task, `", "value": `, SAMPLE_GETTER, fixture.extra_fields, `}`},
			context.temp_allocator,
		)
		if fixture.check_source != "" {
			replaced, _ := strings.replace_all(fixture.check_source, "SAMPLE", SAMPLE_GETTER, context.temp_allocator)
			check = replaced
		}
		source := strings.concatenate(
			{
				`{"type": "validate.rule", "check": `,
				check,
				`, "path": {"type": "value.text", "value": "`,
				FIXTURE_PATH,
				`"}, "rule": "`,
				fixture.rule,
				`"}`,
			},
			context.temp_allocator,
		)

		for sample in fixture.valid {
			seed := make(map[string]engine.Value, context.temp_allocator)
			seed["sample"] = sample
			running, program, result, error := run_with_context(t, source, seed)
			testing.expectf(t, error == .None, "%s (%s) valid sample %v: run error %v", fixture.task, fixture.extra_fields, sample, error)
			if error == .None {
				passed, is_toggle := result.(bool)
				testing.expectf(t, is_toggle && passed, "%s (%s) should accept %v", fixture.task, fixture.extra_fields, sample)
				testing.expectf(t, len(running.findings) == 0, "%s (%s) valid sample %v produced findings: %v", fixture.task, fixture.extra_fields, sample, running.findings)
			}
			destroy_run(&running, &program)
		}

		for sample in fixture.invalid {
			seed := make(map[string]engine.Value, context.temp_allocator)
			seed["sample"] = sample
			running, program, result, error := run_with_context(t, source, seed)
			testing.expectf(t, error == .None, "%s (%s) invalid sample %v: run error %v", fixture.task, fixture.extra_fields, sample, error)
			if error == .None {
				passed, is_toggle := result.(bool)
				testing.expectf(t, is_toggle && !passed, "%s (%s) should reject %v", fixture.task, fixture.extra_fields, sample)
				testing.expectf(t, len(running.findings) == 1, "%s (%s) invalid sample %v should produce exactly one finding, got %d", fixture.task, fixture.extra_fields, sample, len(running.findings))
				if len(running.findings) == 1 {
					finding := running.findings[0]
					testing.expectf(
						t,
						finding.rule == fixture.rule,
						"%s (%s) finding rule mismatch: got %q want %q",
						fixture.task,
						fixture.extra_fields,
						finding.rule,
						fixture.rule,
					)
					// The path is the authored one, verbatim. validate.rule
					// reports what the author wrote; it never derives a path
					// from the check it wrapped.
					testing.expectf(
						t,
						finding.path == FIXTURE_PATH,
						"%s (%s) finding path mismatch: got %q want %q",
						fixture.task,
						fixture.extra_fields,
						finding.path,
						FIXTURE_PATH,
					)
					// No fixture authors a "parameters" field, and no
					// validator in the catalog — the parameterized
					// composites (ip version, credit_card brand, isbn
					// edition, postal_code country) included — invents one.
					// A parameterized composite binds its argument at
					// COMPILE time, into the expansion; the argument is not
					// a run-time value and never reaches the finding. If a
					// validator ever should carry its argument through to
					// rendering, that is a deliberate change to
					// validate.rule's authored parameters, and this
					// assertion is what will notice.
					testing.expectf(
						t,
						len(finding.parameters) == 0,
						"%s (%s) finding carried %d parameters; the fixture authored none",
						fixture.task,
						fixture.extra_fields,
						len(finding.parameters),
					)
				}
			}
			destroy_run(&running, &program)
		}
	}
}

// 128 single-letter, dot-separated labels: 255 characters, each label
// well inside the 63-character label limit so the shape check passes —
// only the 253-character overall-length guard should reject it.
@(private = "file")
build_long_domain :: proc(t: ^testing.T) -> string {
	builder := strings.builder_make(context.temp_allocator)
	for position := 0; position < 128; position += 1 {
		if position > 0 {
			strings.write_string(&builder, ".")
		}
		strings.write_string(&builder, "a")
	}
	result := strings.to_string(builder)
	testing.expectf(t, len(result) > 253, "test setup: long domain must exceed 253 characters, got %d", len(result))
	return result
}
