import {test, expect} from '@playwright/test';


test.describe("Home Shop Basic Functionality testing", () =>{
    
    test.beforeEach("Setup home", async({page})=>{
       
        const closeDialogX = page.getByRole('button', { name: 'Close dialog' })

        await page.addLocatorHandler(closeDialogX,
            async (locator) =>{
               
                locator.click();
                console.log("Cerrando pop up")
                
            }

        );

        await page.goto("https://beanywoodcafe.com/");
        
    })

    test("Home loads properly", async({page})=>{

        //Check if home title is loaded
        expect(await page.title()).toBe("Beanywood Café");

        //Check if home logo is visible
        await expect(page.locator(".header__logo-image")).toBeVisible();

    })
    
    test("search bar works", async({page})=>{
        
        console.log("Intentando abrir barra de búsqueda");
        await page.getByRole("link",{name:"Buscar"}).click();

        console.log('Buscando "cafe" en el buscador');
        await page.getByPlaceholder("Buscar…").fill("cafe");
        

        await page.waitForTimeout(3000);
        const searchResult = await page.locator(".predictive-search__collections > a").count();
        expect(searchResult).toBeGreaterThan(0);
        console.log(`Items encontrados: ${searchResult}`);
        

    })   

    test("search show's empty results when no sense search is made", async({page})=>{
        
        console.log("Intentando abrir barra de búsqueda");
        await page.getByRole("link",{name:"Buscar"}).click();

        console.log('Buscando "kfdjhgjkhgdhkj234892dhf" en el buscador');
        await page.getByPlaceholder("Buscar…").fill("kfdjhgjkhgdhkj234892dhf");
    

        const visibleMessage = await expect(page.getByText("No se encontraron resultados.")).toBeVisible();

        console.log("El mensaje de no resultados está visible");
        

    })   
     

    test("Cookie banner shows for the first time", async({page})=>{
        await expect(page.locator("[aria-label='Cookie bar']")).toBeVisible();
    })

    test("Shopping cart add products", async({page})=>{

         //Check if home title is loaded
        expect(await page.title()).toBe("Beanywood Café");

        //Check if home logo is visible
        await expect(page.locator(".header__logo-image"))
        .toBeVisible();

        //Go to product detail in the first item
        await page.locator(".fc-card").filter({hasText:"BEANY PANEL TEE"})
        .first()
        .click();

        //Check if redirection is working properly
        await expect(page).toHaveTitle("BEANY PANEL TEE");

        //Select Product's size 
        await page.locator(".variant-picker__option-values")
        .filter({hasText:"L"})
        .click();

        await page.getByRole("button",{
            name:"Añadir a la cesta"
        }).click();

        await expect(page.locator(".text-with-icon[slot='header']"))
        .toHaveText("Cesta (1)");


    })

    test("404 appears when navegate to random url", async({page})=>{

        await page.goto("https://beanywoodcafe.com/89438dsfsd234df");
        await expect(page.getByRole("heading", {level:1})).toHaveText("Página no encontrada");
    })


})
