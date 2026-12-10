package com.openclassroom.devops.orion.microcrm;

import org.springframework.boot.ApplicationArguments;
import org.springframework.boot.ApplicationRunner;
import org.springframework.stereotype.Component;

// Loads one sample organization with one person at startup, when the
// database is empty. Plain Spring Boot: replaces the unmaintained
// spring-boot-data-fixtures library.
@Component
public class InitialDataFixture implements ApplicationRunner {

    private final PersonRepository personRepository;

    private final OrganizationRepository organizationRepository;

    public InitialDataFixture(PersonRepository personRepository, OrganizationRepository organizationRepository) {
        this.personRepository = personRepository;
        this.organizationRepository = organizationRepository;
    }

    @Override
    public void run(ApplicationArguments args) {
        if (personRepository.count() > 0) {
            return;
        }

        Person jdoe = new Person("John", "Doe", "jdoe@example.net");

        Organization orionInc = new Organization();
        orionInc.setName("Orion Incorporated");
        orionInc.addPerson(jdoe);

        organizationRepository.save(orionInc);
    }

}
