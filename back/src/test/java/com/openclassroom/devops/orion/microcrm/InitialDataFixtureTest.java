package com.openclassroom.devops.orion.microcrm;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import org.junit.jupiter.api.Test;
import org.mockito.ArgumentCaptor;

class InitialDataFixtureTest {

    private final PersonRepository personRepository = mock(PersonRepository.class);

    private final OrganizationRepository organizationRepository = mock(OrganizationRepository.class);

    private final InitialDataFixture fixture = new InitialDataFixture(personRepository, organizationRepository);

    @Test
    void whenDatabaseIsEmpty_thenLoadsSampleOrganization() {
        when(personRepository.count()).thenReturn(0L);

        fixture.run(null);

        ArgumentCaptor<Organization> saved = ArgumentCaptor.forClass(Organization.class);
        verify(organizationRepository).save(saved.capture());
        assertEquals("Orion Incorporated", saved.getValue().getName());
        assertEquals("jdoe@example.net", saved.getValue().getPersons().get(0).getEmail());
    }

    @Test
    void whenDataAlreadyExists_thenLoadsNothing() {
        when(personRepository.count()).thenReturn(1L);

        fixture.run(null);

        verify(organizationRepository, never()).save(any());
    }
}
