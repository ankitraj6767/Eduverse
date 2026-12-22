-- Inert generic custom-page storage only. No controller, public route, grant
-- catalog entry, role holder, tenant ACL/policy, backfill or published page.
-- The existing homepage and Academic Programs storage is not changed.
-- See CUSTOM_PUBLIC_PAGE_BUILDER_GATES.md for separately gated activation.
create function valid_school_custom_page_key(value text) returns boolean
language sql immutable set search_path=pg_catalog as $$
    select coalesce(value ~ '^[a-z][a-z0-9-]{0,39}$' and value !~ '-$' and value not like '%--%'
      and value not in ('home','homepage','academic-programs','programs','admissions','admission-forms',
        'apply','application','sign-in','login','workspace','admin','api','sitemap','robots','assets','files','media'),false)
$$;

-- Structural floor only; the versioned bounded Java parser must additionally
-- validate raw UTF-8/duplicates, normalization, plain text and URL policy.
-- This does not certify manually authored text as free of personal data.
create function valid_school_custom_page_document(doc jsonb) returns boolean
language plpgsql immutable set search_path=pg_catalog as $$
declare block jsonb; item jsonb; kind text; target text; links text[]:=array[]::text[];
        questions text[]; question text; block_index int:=0; has_content boolean:=false; faq boolean:=false;
begin
    if doc is null or jsonb_typeof(doc) is distinct from 'object'
       or not(doc ?& array['schemaVersion','title','blocks']) or doc-array['schemaVersion','title','blocks']<>'{}'::jsonb
       or jsonb_typeof(doc->'schemaVersion') is distinct from 'number' or doc->>'schemaVersion'<>'1'
       or jsonb_typeof(doc->'title') is distinct from 'string' or char_length(doc->>'title') not between 1 and 100
       or btrim(doc->>'title')='' or jsonb_typeof(doc->'blocks') is distinct from 'array' then return false; end if;
    if jsonb_array_length(doc->'blocks') not between 1 and 8 then return false; end if;
    for block in select part from jsonb_array_elements(doc->'blocks') b(part) loop
        block_index:=block_index+1;
        if jsonb_typeof(block) is distinct from 'object' or not(block ?& array['kind','heading'])
            or jsonb_typeof(block->'kind') is distinct from 'string' or jsonb_typeof(block->'heading') is distinct from 'string'
            or char_length(block->>'heading') not between 1 and 100 or btrim(block->>'heading')='' then return false; end if;
        kind:=block->>'kind';
        if kind in ('HERO','TEXT') then
            if kind='HERO' and block_index<>1 then return false; end if;
            if not(block ? 'body') or block-array['kind','heading','body']<>'{}'::jsonb
                or jsonb_typeof(block->'body') is distinct from 'string' or char_length(block->>'body') not between 1 and 600
                or btrim(block->>'body')='' then return false; end if;
            has_content:=true;
        elsif kind='FAQ' then
            if faq or not(block ? 'questions') or block-array['kind','heading','questions']<>'{}'::jsonb
                or jsonb_typeof(block->'questions') is distinct from 'array' then return false; end if;
            if jsonb_array_length(block->'questions') not between 1 and 6 then return false; end if;
            faq:=true; has_content:=true; questions:=array[]::text[];
            for item in select part from jsonb_array_elements(block->'questions') q(part) loop
                if jsonb_typeof(item) is distinct from 'object' or not(item ?& array['question','answer'])
                    or item-array['question','answer']<>'{}'::jsonb
                    or jsonb_typeof(item->'question') is distinct from 'string' or char_length(item->>'question') not between 1 and 160
                    or jsonb_typeof(item->'answer') is distinct from 'string' or char_length(item->>'answer') not between 1 and 480
                    or btrim(item->>'question')='' or btrim(item->>'answer')='' then return false; end if;
                question:=item->>'question';
                if question=any(questions) then return false; end if;
                questions:=array_append(questions,question);
            end loop;
        elsif kind='SCHOOL_LINK' then
            if not(block ? 'target') or block-array['kind','heading','target']<>'{}'::jsonb
                or jsonb_typeof(block->'target') is distinct from 'string' then return false; end if;
            target:=block->>'target';
            if target not in ('HOME','ADMISSIONS') or target=any(links) then return false; end if;
            links:=array_append(links,target);
        else return false;
        end if;
    end loop;
    return has_content;
end $$;

create table school_custom_page_draft (
    school_id uuid not null references school(id),
    page_key varchar(40) not null check(valid_school_custom_page_key(page_key)),
    revision bigint not null check(revision between 1 and 9007199254740991),
    predecessor_revision bigint,
    id uuid not null check(id<>'00000000-0000-0000-0000-000000000000'::uuid),
    author_subject varchar(255) not null check(btrim(author_subject)<>''),
    recorded_at timestamptz not null default clock_timestamp() check(isfinite(recorded_at)),
    document jsonb not null check(octet_length(document::text)<=24576 and valid_school_custom_page_document(document)),
    primary key(school_id,page_key,revision),
    unique(school_id,id),
    unique(school_id,page_key,revision,author_subject),
    foreign key(school_id,author_subject) references school_membership(school_id,subject),
    foreign key(school_id,page_key,predecessor_revision) references school_custom_page_draft(school_id,page_key,revision),
    check((revision=1 and predecessor_revision is null) or
          (revision>1 and predecessor_revision is not null and predecessor_revision=revision-1))
);

-- An immutable event chain, not a mutable pointer. WITHDRAW is terminal for
-- the immediately preceding PUBLISH until a new explicitly reviewed publish.
-- No implicit rollback to an older draft or automatic activation is implied.
create table school_custom_page_publication (
    school_id uuid not null references school(id),
    page_key varchar(40) not null check(valid_school_custom_page_key(page_key)),
    revision bigint not null check(revision between 1 and 9007199254740991),
    predecessor_revision bigint,
    predecessor_kind varchar(8),
    predecessor_draft_revision bigint,
    id uuid not null check(id<>'00000000-0000-0000-0000-000000000000'::uuid),
    change_kind varchar(8) not null check(change_kind in ('PUBLISH','WITHDRAW')),
    reviewed_draft_revision bigint not null check(reviewed_draft_revision between 1 and 9007199254740991),
    reviewed_author_subject varchar(255) not null,
    reviewer_subject varchar(255) not null check(btrim(reviewer_subject)<>''),
    recorded_at timestamptz not null default clock_timestamp() check(isfinite(recorded_at)),
    primary key(school_id,page_key,revision),
    unique(school_id,id),
    unique(school_id,page_key,revision,change_kind,reviewed_draft_revision),
    foreign key(school_id,page_key,reviewed_draft_revision,reviewed_author_subject)
        references school_custom_page_draft(school_id,page_key,revision,author_subject),
    foreign key(school_id,reviewer_subject) references school_membership(school_id,subject),
    foreign key(school_id,page_key,predecessor_revision,predecessor_kind,predecessor_draft_revision)
        references school_custom_page_publication(school_id,page_key,revision,change_kind,reviewed_draft_revision),
    check((revision=1 and predecessor_revision is null and predecessor_kind is null and predecessor_draft_revision is null
             and change_kind='PUBLISH')
       or (revision>1 and predecessor_revision is not null and predecessor_revision=revision-1
             and predecessor_kind is not null and predecessor_kind in ('PUBLISH','WITHDRAW')
             and predecessor_draft_revision is not null and predecessor_draft_revision between 1 and 9007199254740991)),
    check((change_kind='PUBLISH' and reviewer_subject<>reviewed_author_subject
             and (revision=1 or (predecessor_kind='PUBLISH' and reviewed_draft_revision>predecessor_draft_revision)
                 or (predecessor_kind='WITHDRAW' and reviewed_draft_revision>=predecessor_draft_revision)))
       or (change_kind='WITHDRAW' and revision>1 and predecessor_kind='PUBLISH'
             and reviewed_draft_revision=predecessor_draft_revision))
);

-- Prevent mutation by any ordinary SQL writer, including an accidentally
-- expanded table ACL. Privileged maintenance/disabling triggers is outside
-- this policy and must be a separately reviewed migration/retention decision.
create function reject_school_custom_page_mutation() returns trigger
language plpgsql set search_path=pg_catalog as $$
begin
    raise exception 'Custom page revision history is append-only' using errcode='55000';
end $$;
create trigger custom_page_draft_append_only before update or delete or truncate on school_custom_page_draft
    for each statement execute function reject_school_custom_page_mutation();
create trigger custom_page_publication_append_only before update or delete or truncate on school_custom_page_publication
    for each statement execute function reject_school_custom_page_mutation();

alter table school_custom_page_draft enable row level security;
alter table school_custom_page_draft force row level security;
alter table school_custom_page_publication enable row level security;
alter table school_custom_page_publication force row level security;
-- Default deny, even if someone mistakenly grants table SELECT. Tenant policies
-- and application privileges are separate future review; no data or role gets them here.
revoke all on school_custom_page_draft,school_custom_page_publication from public,edu_app;
revoke all on function valid_school_custom_page_key(text),valid_school_custom_page_document(jsonb),
    reject_school_custom_page_mutation() from public,edu_app;
