import 'package:bible_pedia_dart/bible_pedia.dart';
import 'package:test/test.dart';

void main() {
  group('RelationshipKindDescriptor', () {
    test('round-trips localized directional labels and inverse semantics', () {
      final descriptor = RelationshipKindDescriptor(
        id: 'parent',
        outgoingLabel: 'Parent',
        incomingLabel: 'Child',
        inverseKindId: 'child',
        description: 'A parent-child relationship.',
      );

      expect(
        descriptor.labelForDirection(EntryRelationshipDirection.outgoing),
        'Parent',
      );
      expect(
        descriptor.labelForDirection(EntryRelationshipDirection.incoming),
        'Child',
      );
      expect(
        descriptor.kindForDirection(EntryRelationshipDirection.outgoing),
        'parent',
      );
      expect(
        descriptor.kindForDirection(EntryRelationshipDirection.incoming),
        'child',
      );
      expect(
        RelationshipKindDescriptor.fromJson(descriptor.toJson()),
        descriptor,
      );
    });

    test('requires stable IDs and non-blank labels', () {
      expect(
        () => RelationshipKindDescriptor(
          id: 'Parent Of',
          outgoingLabel: 'Parent',
          incomingLabel: 'Child',
        ),
        throwsArgumentError,
      );
      expect(
        () => RelationshipKindDescriptor(
          id: 'parent',
          outgoingLabel: ' ',
          incomingLabel: 'Child',
        ),
        throwsArgumentError,
      );
    });
  });

  group('dataset relationship kinds', () {
    test('exposes descriptors and resolves reverse presentation', () {
      final child = _entry('person/child');
      final parent = _entry('person/parent');
      final dataset = BibleEncyclopediaBundle(
        languageCode: 'en',
        contentVersion: 'test',
        relationshipKinds: [
          RelationshipKindDescriptor(
            id: 'parent',
            outgoingLabel: 'Parent',
            incomingLabel: 'Child',
            inverseKindId: 'child',
          ),
          RelationshipKindDescriptor(
            id: 'child',
            outgoingLabel: 'Child',
            incomingLabel: 'Parent',
            inverseKindId: 'parent',
          ),
        ],
        entries: [
          _entry(
            child.id,
            relationships: [
              EntryLink(
                target: parent.title,
                label: parent.title,
                entryId: parent.id,
                kind: 'parent',
              ),
            ],
          ),
          parent,
        ],
      );

      final descriptor = dataset.relationshipKindById('parent')!;
      final incoming = dataset.incomingRelationshipsTo(parent.id).single;
      expect(dataset.relationshipKinds, hasLength(2));
      expect(descriptor.labelForDirection(incoming.direction), 'Child');
      expect(descriptor.kindForDirection(incoming.direction), 'child');

      const codec = BiblePediaBundleCodec();
      final restored = codec.decodeString(codec.encodeString(dataset));
      expect(restored.relationshipKinds, dataset.relationshipKinds);
      expect(restored.relationshipKindById('parent'), descriptor);
    });

    test('validates declarations while preserving descriptor-free bundles', () {
      final target = _entry('person/target');
      final source = _entry(
        'person/source',
        relationships: [
          EntryLink(
            target: target.title,
            label: target.title,
            entryId: target.id,
            kind: 'legacy free-form kind',
          ),
        ],
      );
      final legacy = BibleEncyclopediaBundle(
        languageCode: 'en',
        contentVersion: 'legacy',
        entries: [source, target],
      );

      expect(legacy.relationshipKinds, isEmpty);
      const codec = BiblePediaBundleCodec();
      expect(codec.encode(legacy), isNot(contains('relationshipKinds')));
      expect(
        codec
            .decodeString(codec.encodeString(legacy))
            .outgoingRelationshipsFrom(source.id)
            .single
            .kind,
        'legacy free-form kind',
      );

      expect(
        () => BibleEncyclopediaBundle(
          languageCode: 'en',
          contentVersion: 'typed',
          relationshipKinds: const [],
          entries: [source, target],
        ),
        throwsArgumentError,
      );
    });

    test('rejects invalid inverse declarations', () {
      expect(
        () => BibleEncyclopediaBundle(
          languageCode: 'en',
          contentVersion: 'typed',
          relationshipKinds: [
            RelationshipKindDescriptor(
              id: 'parent',
              outgoingLabel: 'Parent',
              incomingLabel: 'Child',
              inverseKindId: 'child',
            ),
          ],
          entries: const [],
        ),
        throwsArgumentError,
      );

      expect(
        () => BibleEncyclopediaBundle(
          languageCode: 'en',
          contentVersion: 'typed',
          relationshipKinds: [
            RelationshipKindDescriptor(
              id: 'parent',
              outgoingLabel: 'Parent',
              incomingLabel: 'Child',
            ),
            RelationshipKindDescriptor(
              id: 'parent',
              outgoingLabel: 'Ancestor',
              incomingLabel: 'Descendant',
            ),
          ],
          entries: const [],
        ),
        throwsArgumentError,
      );

      expect(
        () => BibleEncyclopediaBundle(
          languageCode: 'en',
          contentVersion: 'typed',
          relationshipKinds: [
            RelationshipKindDescriptor(
              id: 'parent',
              outgoingLabel: 'Parent',
              incomingLabel: 'Child',
              inverseKindId: 'child',
            ),
            RelationshipKindDescriptor(
              id: 'child',
              outgoingLabel: 'Child',
              incomingLabel: 'Parent',
              inverseKindId: 'sibling',
            ),
            RelationshipKindDescriptor(
              id: 'sibling',
              outgoingLabel: 'Sibling',
              incomingLabel: 'Sibling',
            ),
          ],
          entries: const [],
        ),
        throwsArgumentError,
      );
    });
  });
}

EncyclopediaEntry _entry(
  String id, {
  Iterable<EntryLink> relationships = const [],
}) => EncyclopediaEntry(
  id: id,
  title: id.split('/').last,
  type: EntryType.person,
  descriptionMarkdown: '',
  bibleReferences: const [],
  relatedEntries: relationships,
  sourcePath: '$id.md',
);
